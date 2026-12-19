import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/PaquetesModel.dart';
import 'local_db_service.dart';
import 'supabase_config.dart';
import 'supabase_service.dart';

class OutboxResult {
  final int subidos;
  final int pendientes;
  final List<String> errores;
  final bool sinRed;
  const OutboxResult({
    this.subidos = 0,
    this.pendientes = 0,
    this.errores = const [],
    this.sinRed = false,
  });
}

/// Cola de salida: todo paquete nuevo se guarda PRIMERO en el dispositivo y
/// luego se sube a la nube cuando hay conexión.
///
/// Antes de subir cada paquete se comprueba que no choque:
///  * clave repetida (otro dispositivo usó el mismo número) → se renumera;
///  * teléfono de cliente ya existente → se usa el cliente que ya está;
///  * tras insertar se vuelve a leer la fila para confirmar que quedó.
/// Se dispara por: conectividad, reconexión de Realtime y un timer de respaldo.
class OutboxService {
  OutboxService._();

  /// Cuántos paquetes siguen sin subir (para mostrar insignia/aviso).
  static final ValueNotifier<int> pendientes = ValueNotifier<int>(0);
  static final ValueNotifier<bool> subiendo = ValueNotifier<bool>(false);

  static bool _corriendo = false;
  static StreamSubscription<List<ConnectivityResult>>? _connSub;
  static RealtimeChannel? _canal;
  static Timer? _timer;

  // ─── UTILIDADES ───────────────────────────────────────────────

  /// UUID v4 generado en el dispositivo (ids de cliente creados sin red).
  static String nuevoUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
        '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }

  static Future<void> refrescarContador() async {
    try {
      pendientes.value = await LocalDbService.contarOutbox();
    } catch (_) {}
  }

  static Future<bool> _hayRed() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.any((c) => c != ConnectivityResult.none);
    } catch (_) {
      return true; // ante la duda, intentar
    }
  }

  static bool _esErrorDeRed(Object e) {
    if (e is TimeoutException || e is SocketException) return true;
    final s = e.toString();
    return s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('ClientException') ||
        s.contains('XMLHttpRequest') ||
        s.contains('Connection closed') ||
        s.contains('Connection refused') ||
        s.contains('Network is unreachable');
  }

  static bool _esClaveDuplicada(Object e) =>
      e is PostgrestException && e.code == '23505';

  // ─── ENCOLAR (guardado local) ─────────────────────────────────

  /// Guarda una foto de forma que sobreviva hasta que haya red.
  static Future<Map<String, dynamic>> _guardarFotoLocal(XFile x) async {
    if (kIsWeb) {
      return {'name': x.name, 'b64': base64Encode(await x.readAsBytes())};
    }
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/pendientes');
      if (!await dir.exists()) await dir.create(recursive: true);
      final dest =
          '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${x.name}';
      await File(x.path).copy(dest);
      return {'name': x.name, 'path': dest};
    } catch (_) {
      return {'name': x.name, 'path': x.path};
    }
  }

  /// Guarda el paquete (y lo necesario para crearlo en la nube) en el
  /// dispositivo. NO requiere red. Devuelve el id de la fila en la cola.
  static Future<int> encolar({
    required Paquete paquete,
    Map<String, dynamic>? clienteNuevo,
    Map<String, dynamic>? clienteActualizar,
    List<XFile> imagenes = const [],
  }) async {
    final fotos = <Map<String, dynamic>>[];
    for (final x in imagenes) {
      fotos.add(await _guardarFotoLocal(x));
    }
    final datos = paquete.toMap();
    final id = await LocalDbService.encolarPaquete(
      idPaq: paquete.idPaq,
      grupoId: paquete.grupoId,
      lugarId: paquete.lugarId,
      payload: {
        'paquete': datos,
        'clienteNuevo': clienteNuevo,
        'clienteActualizar': clienteActualizar,
        'fotos': fotos,
      },
    );
    // Reflejo inmediato en las listas locales (marcado como no sincronizado).
    await LocalDbService.guardarPaqueteOffline(
        idPaq: paquete.idPaq, grupoId: paquete.grupoId, datos: datos);
    await refrescarContador();
    return id;
  }

  // ─── SUSCRIPCIONES: detectar cuándo se puede subir ────────────

  static void iniciarAutoSync() {
    if (_connSub != null) return;
    refrescarContador();

    _connSub = Connectivity().onConnectivityChanged.listen((r) {
      if (r.any((c) => c != ConnectivityResult.none)) sincronizar();
    });

    // Cuando Realtime (re)conecta con el servidor, hay conexión real.
    try {
      _canal = SupabaseConfig.client.channel('outbox-wake').subscribe(
        (status, [error]) {
          if (status == RealtimeSubscribeStatus.subscribed) sincronizar();
        },
      );
    } catch (e) {
      debugPrint('Outbox: no se pudo suscribir a Realtime: $e');
    }

    // Respaldo por si ninguna de las dos señales llega.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (pendientes.value > 0) sincronizar();
    });

    sincronizar();
  }

  static Future<void> detenerAutoSync() async {
    await _connSub?.cancel();
    _connSub = null;
    _timer?.cancel();
    _timer = null;
    final c = _canal;
    _canal = null;
    if (c != null) {
      try {
        await SupabaseConfig.client.removeChannel(c);
      } catch (_) {}
    }
  }

  // ─── SUBIDA ───────────────────────────────────────────────────

  /// Sube todo lo pendiente. Seguro de llamar muchas veces: si ya hay una
  /// subida en curso no arranca otra.
  static Future<OutboxResult> sincronizar() async {
    if (_corriendo) return OutboxResult(pendientes: pendientes.value);
    _corriendo = true;
    subiendo.value = true;
    var subidos = 0;
    final errores = <String>[];
    var sinRed = false;
    try {
      if (!await _hayRed()) {
        sinRed = true;
      } else {
        // Copias mutables: _renumerar actualiza el idPaq en la propia lista.
        final items = (await LocalDbService.obtenerOutbox())
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
        for (final row in items) {
          try {
            await _subirUno(row, items);
            subidos++;
          } catch (e) {
            debugPrint('Outbox: error subiendo ${row['idPaq']}: $e');
            if (_esErrorDeRed(e)) {
              sinRed = true;
              break; // sin red no tiene caso seguir con los demás
            }
            errores.add('${row['idPaq']}: $e');
            await LocalDbService.marcarOutboxError(
                row['id'] as int, e.toString());
          }
        }
      }
    } finally {
      _corriendo = false;
      subiendo.value = false;
      await refrescarContador();
    }
    return OutboxResult(
      subidos: subidos,
      pendientes: pendientes.value,
      errores: errores,
      sinRed: sinRed,
    );
  }

  static Future<void> _guardarPayload(
      int id, Map<String, dynamic> payload, Map<String, dynamic> pq) async {
    payload['paquete'] = pq;
    await LocalDbService.actualizarOutbox(id, payload: payload);
  }

  static Future<void> _subirUno(
      Map<String, dynamic> row, List<Map<String, dynamic>> todos) async {
    final svc = SupabaseService();
    final outId = row['id'] as int;
    final payload = jsonDecode(row['payload'] as String) as Map<String, dynamic>;
    final pq = Map<String, dynamic>.from(payload['paquete'] as Map);
    final grupoId = row['grupoId'] as String;
    final lugarId = row['lugarId'] as String;
    var idPaq = row['idPaq'] as String;

    // ── 1. Cliente nuevo (con comprobación de teléfono repetido) ──
    final cn = payload['clienteNuevo'];
    if (cn != null) {
      final c = Map<String, dynamic>.from(cn as Map);
      final existente =
          await svc.buscarClientePorTelefono((c['Telefono'] ?? '').toString());
      if (existente != null && existente['idClien'] != c['idClien']) {
        // Otro dispositivo ya dio de alta a este cliente: usar ese.
        pq['ClienteId'] = existente['idClien'];
        await LocalDbService.upsertCliente({
          'idClien': existente['idClien'],
          'Nombre': existente['Nombre'],
          'ClavDest': existente['ClavDest'],
          'Direccion': existente['Direccion'],
          'Telefono': existente['Telefono'],
        });
      } else {
        await svc.upsertClienteConId(c);
      }
      payload['clienteNuevo'] = null;
      await _guardarPayload(outId, payload, pq);
    }

    // ── 2. Datos corregidos de un cliente existente ──
    final cu = payload['clienteActualizar'];
    if (cu != null) {
      final c = Map<String, dynamic>.from(cu as Map);
      await svc.actualizarCliente(c['idClien'], c['Nombre'], c['Direccion']);
      payload['clienteActualizar'] = null;
      await _guardarPayload(outId, payload, pq);
    }

    // ── 3-5. Resolver clave, subir fotos, insertar ──
    Map<String, dynamic>? fila;
    for (var intento = 0; intento < 4; intento++) {
      // 3. ¿La clave ya está tomada?
      idPaq = await _resolverClave(
          svc, row, todos, payload, pq, grupoId, lugarId, idPaq);
      final existente = await svc.obtenerPaqueteRawPorId(idPaq, grupoId);

      if (existente != null) {
        if (_esMismo(existente, pq)) {
          fila = existente; // ya se había subido en un intento anterior
          break;
        }
        // Choque con el paquete de otro: pedir un número libre y reintentar.
        idPaq = await _renumerar(
            svc, row, todos, payload, pq, grupoId, lugarId, idPaq,
            forzar: true);
        continue;
      }

      // 4. Fotos (con la clave ya definitiva)
      final fotos = (payload['fotos'] as List?) ?? [];
      if (fotos.isNotEmpty) {
        final xfiles = <XFile>[];
        for (final f in fotos) {
          final m = Map<String, dynamic>.from(f as Map);
          if (m['b64'] != null) {
            xfiles.add(XFile.fromData(base64Decode(m['b64']),
                name: m['name']));
          } else if (m['path'] != null && await File(m['path']).exists()) {
            xfiles.add(XFile(m['path'], name: m['name']));
          }
        }
        if (xfiles.isNotEmpty) {
          pq['fotsPaq'] =
              await svc.subirImagenesYObtenerCadena(grupoId + idPaq, xfiles);
        }
        for (final f in fotos) {
          final p = (f as Map)['path'];
          if (p != null) {
            try {
              await File(p).delete();
            } catch (_) {}
          }
        }
        payload['fotos'] = [];
        await _guardarPayload(outId, payload, pq);
      }

      // 5. Insertar
      try {
        await svc.insertarPaqueteOrThrow(pq);
      } catch (e) {
        if (_esClaveDuplicada(e)) {
          // Carrera: alguien tomó la clave entre la revisión y el insert.
          idPaq = await _renumerar(
              svc, row, todos, payload, pq, grupoId, lugarId, idPaq,
              forzar: true);
          continue;
        }
        rethrow;
      }
      fila = await svc.obtenerPaqueteRawPorId(idPaq, grupoId);
      break;
    }

    // ── 6. Confirmar que realmente quedó en la nube ──
    fila ??= await svc.obtenerPaqueteRawPorId(idPaq, grupoId);
    if (fila == null) {
      throw Exception('No se pudo confirmar el paquete $idPaq en la nube');
    }

    // ── 7. Limpiar cola y dejar el caché con la fila oficial ──
    await LocalDbService.guardarPaquetes([fila]);
    await LocalDbService.marcarPaqueteComoSincronizado(idPaq,
        grupoId: grupoId);
    await LocalDbService.eliminarOutbox(outId);
  }

  /// ¿La fila de la nube es este mismo paquete (reintento) y no otro?
  static bool _esMismo(Map<String, dynamic> nube, Map<String, dynamic> pq) {
    return (nube['creoId'] ?? '') == (pq['creoId'] ?? '') &&
        (nube['ClienteId'] ?? '') == (pq['ClienteId'] ?? '') &&
        (nube['ClienteNom'] ?? '') == (pq['ClienteNom'] ?? '') &&
        (nube['TelCli'] ?? '') == (pq['TelCli'] ?? '');
  }

  /// Si otro paquete pendiente MÁS ANTIGUO de este dispositivo ya usa la
  /// misma clave, este se renumera antes de tocar la nube.
  static Future<String> _resolverClave(
    SupabaseService svc,
    Map<String, dynamic> row,
    List<Map<String, dynamic>> todos,
    Map<String, dynamic> payload,
    Map<String, dynamic> pq,
    String grupoId,
    String lugarId,
    String idPaq,
  ) async {
    final outId = row['id'] as int;
    final choca = todos.any((o) =>
        (o['id'] as int) < outId &&
        o['grupoId'] == grupoId &&
        o['idPaq'] == idPaq);
    if (!choca) return idPaq;
    return _renumerar(svc, row, todos, payload, pq, grupoId, lugarId, idPaq,
        forzar: true);
  }

  /// Busca el siguiente número libre (en la nube y entre los pendientes
  /// locales) y actualiza cola + caché con la clave nueva.
  static Future<String> _renumerar(
    SupabaseService svc,
    Map<String, dynamic> row,
    List<Map<String, dynamic>> todos,
    Map<String, dynamic> payload,
    Map<String, dynamic> pq,
    String grupoId,
    String lugarId,
    String idAnterior, {
    required bool forzar,
  }) async {
    final outId = row['id'] as int;
    var n = await svc.maxNumeroPaquete(grupoId, lugarId) + 1;
    final ocupados = todos
        .where((o) => o['id'] != outId && o['grupoId'] == grupoId)
        .map((o) => o['idPaq'] as String)
        .toSet();
    String candidato() => '$lugarId${n.toString().padLeft(3, '0')}';
    while (ocupados.contains(candidato())) {
      n++;
    }
    final nuevo = candidato();
    pq['idPaq'] = nuevo;
    row['idPaq'] = nuevo; // para que las siguientes revisiones lo vean
    await LocalDbService.actualizarOutbox(outId, idPaq: nuevo);
    await _guardarPayload(outId, payload, pq);
    await LocalDbService.eliminarPaqueteCache(idAnterior, grupoId);
    await LocalDbService.guardarPaqueteOffline(
        idPaq: nuevo, grupoId: grupoId, datos: pq);
    debugPrint('Outbox: clave $idAnterior ocupada → $nuevo');
    return nuevo;
  }
}
