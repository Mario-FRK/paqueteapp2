import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:paqueteapp/models/ClientesModel.dart';
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:paqueteapp/models/UsuarioModel.dart';

import '../providers/preferen_usr.dart';
import '../services/supabase_config.dart';

class SupabaseService {
  final supabase = SupabaseConfig.client;
  final PreferencesUsr _preferences = PreferencesUsr();

  // ─── AUTH ──────────────────────────────────────────────────────

  bool isLoggedIn() => supabase.auth.currentSession != null;

  User? getCurrentUser() => supabase.auth.currentUser;

  Future<bool> login(String email, String password) async {
    // Cada paso lanza un mensaje distinto para saber QUÉ falló (antes todo
    // se mostraba como "credenciales inválidas").
    final AuthResponse authResponse;
    try {
      authResponse = await supabase.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    } on AuthException catch (e) {
      debugPrint('Login auth error: ${e.message} (${e.statusCode})');
      throw Exception('Acceso denegado: ${e.message}');
    }
    final user = authResponse.user;
    if (user == null) return false;

    final Map<String, dynamic> response;
    try {
      response = await supabase
          .from('profiles')
          .select()
          .eq('id', user.id)
          .single();
    } on PostgrestException catch (e) {
      debugPrint('Login perfil error: ${e.message}');
      await supabase.auth.signOut();
      throw Exception(
          'Entró tu usuario pero no se pudo leer su perfil en la tabla '
          'profiles (¿falta el INSERT con su UUID o el id no coincide?): '
          '${e.message}');
    }

    await _preferences.saveUser(
      user.id,
      response['Nombre'] ?? '',
      response['Telefono'] ?? '',
      response['RolUsr'] ?? '',
      response['ClaveFolio'] ?? '',
    );
    return true;
  }

  Future<void> logout(BuildContext context) async {
    await supabase.auth.signOut();
    await _preferences.clearUser();
    if (context.mounted) {
      Navigator.pushReplacementNamed(context, '/loguin');
    }
  }

  // ─── LUGARES ──────────────────────────────────────────────────

  Future<void> insertarLugar(Lugar lugar) async {
    await supabase.from('lugares').insert(lugar.toMap());
  }

  Future<List<Lugar>> obtenerLugares() async {
    final response = await supabase
        .from('lugares')
        .select()
        .order('idClav', ascending: true);
    return (response as List)
        .map((item) => Lugar.fromMap(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> cambiarStatusLugar(String idClav, bool nuevoStatus) async {
    await supabase
        .from('lugares')
        .update({'statuslug': nuevoStatus}).eq('idClav', idClav);
  }

  Future<void> actualizarLugar(Lugar lugar) async {
    await supabase
        .from('lugares')
        .update({'Precio': lugar.precio}).eq('idClav', lugar.idClav);
  }

  // ─── GRUPOS ───────────────────────────────────────────────────

  Future<void> insertarGrupo(Grupo grupo) async {
    await supabase.from('Grupos').insert(grupo.toMap());
  }

  /// Trae grupos activos (status=1)
  Future<List<Grupo>> obtenerGruposActivos() async {
    final data = await supabase
        .from('Grupos')
        .select()
        .eq('status', 1)
        .order('FecCrea', ascending: false);
    return (data as List).map((e) => Grupo.fromMap(e)).toList();
  }

  /// Trae grupos finalizados o cancelados (status 2 o 3)
  Future<List<Grupo>> obtenerGruposHistorico() async {
    final data = await supabase
        .from('Grupos')
        .select()
        .inFilter('status', [2, 3])
        .order('FecCrea', ascending: false);
    return (data as List).map((e) => Grupo.fromMap(e)).toList();
  }

  /// Mantener compatibilidad con el filtro por meses donde se use
  Future<List<Grupo>> obtenerGrupos({required int meses}) async {
    final ahora = DateTime.now();
    final fechaLimite = DateTime(ahora.year, ahora.month - (meses - 1));
    final data = await supabase
        .from('Grupos')
        .select()
        .gte('FecCrea', fechaLimite.toIso8601String())
        .order('FecCrea', ascending: false);
    return (data as List).map((e) => Grupo.fromMap(e)).toList();
  }

  Future<void> actualizarStatusGrupo(String idGrupo, int nuevoStatus) async {
    await supabase
        .from('Grupos')
        .update({'status': nuevoStatus}).eq('IdGrupo', idGrupo);
  }

  Future<List<Map<String, dynamic>>> obtenerGruposDropdown() async {
    final data = await supabase
        .from('Grupos')
        .select('IdGrupo, NombreGrup, destino')
        .eq('status', 1)
        .order('FecCrea', ascending: false);
    return List<Map<String, dynamic>>.from(data);
  }

  // ─── USUARIOS ─────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> obtenerUsuarios() async {
    final data = await supabase
        .from('profiles')
        .select()
        .order('Nombre', ascending: true);
    return List<Map<String, dynamic>>.from(data);
  }

  /// Genera la siguiente ClaveFolio para el país y rol dado
  /// Formato: MX01A, MX02P, US01A, etc.
  Future<String> _generarProximaClave({
    required String pais,
    required String rol,
  }) async {
    final rolCode = rol == 'Admin' ? 'A' : 'P';
    final patron = '$pais%$rolCode'; // MX%A, US%P

    final data = await supabase
        .from('profiles')
        .select('ClaveFolio')
        .like('ClaveFolio', patron)
        .order('ClaveFolio', ascending: false)
        .limit(1);

    int siguiente = 1;
    if (data.isNotEmpty) {
      final ultima = data.first['ClaveFolio'] as String;
      // Formato: MX01A → extrae "01"
      if (ultima.length >= 4) {
        final numero = ultima.substring(2, 4);
        siguiente = (int.tryParse(numero) ?? 0) + 1;
      }
    }

    return await Usuario.generarClaveFolio(
      pais: pais,
      rol: rol,
      secuencial: siguiente,
    );
  }

  Future<String?> crearUsuario({
    required String email,
    required String password,
    required String nombre,
    required String rol,
    required String pais,
    required String? telefono,
  }) async {
    try {
      // Sesión del admin: si "Confirm email" está apagado, signUp abre sesión
      // como el usuario nuevo y hay que devolver la del admin.
      final sesionAdmin = supabase.auth.currentSession;

      // 1. Crear usuario en auth
      final authResponse = await supabase.auth.signUp(
        email: email,
        password: password,
      );

      if (authResponse.user == null) {
        debugPrint('Error: No se creó usuario en auth');
        return null;
      }

      final userId = authResponse.user!.id;

      // Restaurar al admin para que el alta del perfil se haga como admin.
      final refresh = sesionAdmin?.refreshToken;
      if (refresh != null && supabase.auth.currentUser?.id != sesionAdmin!.user.id) {
        await supabase.auth.setSession(refresh);
      }

      // 2. Generar clave folio
      final claveFolio = await _generarProximaClave(pais: pais, rol: rol);

      // 3. Insertar profile con el ID del usuario auth
      await supabase.from('profiles').insert({
        'id': userId,
        'Nombre': nombre,
        'RolUsr': rol,
        'ClaveFolio': claveFolio,
        'Telefono': telefono,
      });

      return userId;
    } catch (e) {
      debugPrint('Error creando usuario: $e');
      return null;
    }
  }

  Future<void> actualizarUsuario({
    required String id,
    required String nombre,
    required String rol,
    required String? telefono,
  }) async {
    await supabase.from('profiles').update({
      'Nombre': nombre,
      'RolUsr': rol,
      'Telefono': telefono,
    }).eq('id', id);
  }

  Future<void> eliminarUsuario(String id) async {
    await supabase.from('profiles').delete().eq('id', id);
  }


  // ─── CLIENTES ─────────────────────────────────────────────────

  /// Busca cliente exacto por teléfono. Retorna null si no existe.
  Future<Map<String, dynamic>?> buscarClientePorTelefono(String tel) async {
    try {
      final data = await supabase
          .from('Clientes')
          .select()
          .eq('Telefono', tel)
          .maybeSingle();
      return data;
    } catch (_) {
      return null;
    }
  }

  /// Actualiza nombre y dirección de un cliente existente
  Future<void> actualizarCliente(
      String idClien, String nombre, String direccion) async {
    await supabase.from('Clientes').update({
      'Nombre': nombre,
      'Direccion': direccion,
    }).eq('idClien', idClien);
  }

  Future<String?> insertarCliente(Cliente cliente) async {
    try {
      final response = await supabase
          .from('Clientes')
          .insert({
            'Nombre': cliente.ClienNomb,
            'ClavDest': cliente.ClienLug,
            'Direccion': cliente.ClienDir,
            'Telefono': cliente.ClienTel,
          })
          .select('idClien')
          .single();
      return response['idClien'] as String?;
    } catch (e) {
      debugPrint('Error insertarCliente: $e');
      return null;
    }
  }

  /// Descarga todos los clientes de Supabase (para el caché local)
  Future<List<Map<String, dynamic>>> descargarTodosLosClientes() async {
    final data = await supabase
        .from('Clientes')
        .select()
        .order('Nombre', ascending: true);
    return List<Map<String, dynamic>>.from(data);
  }

  Future<List<Map<String, dynamic>>> buscarClientes({
    String nombre = '',
    String telefono = '',
  }) async {
    try {
      if (nombre.isEmpty && telefono.isEmpty) return [];
      var query = supabase.from('Clientes').select();
      if (nombre.isNotEmpty && telefono.isNotEmpty) {
        return await query
            .ilike('Nombre', '%$nombre%')
            .ilike('Telefono', '%$telefono%');
      }
      if (nombre.isNotEmpty) return await query.ilike('Nombre', '%$nombre%');
      if (telefono.isNotEmpty) {
        return await query.ilike('Telefono', '%$telefono%');
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  // ─── PAQUETES ─────────────────────────────────────────────────

  Future<bool> insertarPaquete(Paquete paquete) async {
    try {
      await supabase.from('Paquetes').insert(paquete.toMap());
      return true;
    } catch (e) {
      return false;
    }
  }

  // ─── SUBIDA DESDE LA COLA LOCAL (outbox) ──────────────────────

  /// Alta/actualización idempotente de un cliente con id generado en el
  /// dispositivo (si se reintenta, no se duplica).
  Future<void> upsertClienteConId(Map<String, dynamic> c) async {
    await supabase.from('Clientes').upsert({
      'idClien': c['idClien'],
      'Nombre': c['Nombre'],
      'ClavDest': c['ClavDest'],
      'Direccion': c['Direccion'],
      'Telefono': c['Telefono'],
    });
  }

  /// Fila completa del paquete en la nube, o null si no existe.
  Future<Map<String, dynamic>?> obtenerPaqueteRawPorId(
      String idPaq, String grupoId) async {
    return await supabase
        .from('Paquetes')
        .select()
        .eq('idPaq', idPaq)
        .eq('GrupoId', grupoId)
        .maybeSingle();
  }

  /// Mayor número usado en la nube para ese viaje y lugar (0 si no hay).
  /// Las claves son `<lugar><número de 3 dígitos>`.
  Future<int> maxNumeroPaquete(String grupoId, String lugarId) async {
    final data = await supabase
        .from('Paquetes')
        .select('idPaq')
        .eq('GrupoId', grupoId)
        .like('idPaq', '$lugarId%');
    var max = 0;
    for (final r in data) {
      final id = (r['idPaq'] ?? '').toString();
      final n = int.tryParse(id.substring(lugarId.length)) ?? 0;
      if (n > max) max = n;
    }
    return max;
  }

  /// Inserta el paquete y LANZA el error (a diferencia de [insertarPaquete]),
  /// para que la cola distinga choque de clave de falta de red.
  Future<void> insertarPaqueteOrThrow(Map<String, dynamic> map) async {
    await supabase.from('Paquetes').insert(map);
  }

  /// Retorna los paquetes como Map (para guardar en SQLite sin parsear)
  Future<List<Map<String, dynamic>>> obtenerPaquetesRaw({
    required String grupoId,
    String? lugarId,
  }) async {
    var consulta = supabase.from('Paquetes').select();
    consulta = consulta.eq('GrupoId', grupoId);
    if (lugarId != null && lugarId.isNotEmpty) {
      consulta = consulta.eq('LugarId', lugarId);
    }
    final data = await consulta;
    return List<Map<String, dynamic>>.from(data);
  }

  Future<List<Paquete>> obtenerPaquetes({
    required String grupoId,
    String? lugarId,
  }) async {
    var consulta = supabase.from('Paquetes').select('*');
    consulta = consulta.eq('GrupoId', grupoId);
    if (lugarId != null && lugarId.isNotEmpty) {
      consulta = consulta.eq('LugarId', lugarId);
    }
    final data = await consulta;
    return (data as List).map((item) => Paquete.fromMap(item)).toList();
  }

  /// Obtiene paquetes de un grupo, ordenados por lugar (para reportes)
  Future<List<Paquete>> obtenerPaquetesPorLugar({
    required String grupoId,
  }) async {
    final data = await supabase
        .from('Paquetes')
        .select('*')
        .eq('GrupoId', grupoId)
        .order('LugarId', ascending: true);
    return (data as List).map((item) => Paquete.fromMap(item)).toList();
  }

  /// Actualiza los datos editables de un paquete (productos, datos cliente, peso, total, fotos, observa)
  Future<bool> actualizarPaquete({
    required String idPaq,
    required String grupoId,
    required String clienteNom,
    required String telCli,
    required String clienteDir,
    required String nombreEnvia,
    required String telEnvia,
    required List<dynamic> productos,
    required String observa,
    required double peso,
    required double total,
    required String? fotsPaq,
    required int statusP,
  }) async {
    try {
      await supabase.from('Paquetes').update({
        'ClienteNom': clienteNom,
        'TelCli': telCli,
        'ClienteDir': clienteDir,
        'NombreEnvia': nombreEnvia,
        'TelEnvia': telEnvia,
        'Productos': productos,
        'Observa': observa,
        'Peso': peso,
        'Total': total,
        'fotsPaq': fotsPaq,
        'StatusP': statusP,
      }).eq('idPaq', idPaq).eq('GrupoId', grupoId);
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> cambiarStatusPaquete(
      String idPaq, String grupoId, int nuevoStatus) async {
    await supabase
        .from('Paquetes')
        .update({'StatusP': nuevoStatus})
        .eq('idPaq', idPaq)
        .eq('GrupoId', grupoId);
  }

  // ─── BLOQUEO COLABORATIVO ─────────────────────────────────────

  /// Toma el bloqueo de edición en un paquete. Retorna true si tuvo éxito.
  Future<bool> tomarBloqueo({
    required String idPaq,
    required String grupoId,
    required String userId,
    required String userNom,
  }) async {
    try {
      // Revisar si ya hay un bloqueo activo de otro usuario
      final data = await supabase
          .from('Paquetes')
          .select('editando_por, editando_at')
          .eq('idPaq', idPaq)
          .eq('GrupoId', grupoId)
          .single();

      final editandoPor = data['editando_por'];
      final editandoAt = data['editando_at'] != null
          ? DateTime.tryParse(data['editando_at'])
          : null;

      // Si hay otro usuario editando y el bloqueo es reciente (< 5 min), rechazar
      if (editandoPor != null &&
          editandoPor != userId &&
          editandoAt != null &&
          DateTime.now().difference(editandoAt).inMinutes < 5) {
        return false;
      }

      // Tomar bloqueo
      await supabase.from('Paquetes').update({
        'editando_por': userId,
        'editando_nom': userNom,
        'editando_at': DateTime.now().toIso8601String(),
      }).eq('idPaq', idPaq).eq('GrupoId', grupoId);

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Renueva el timestamp del bloqueo (heartbeat cada ~2 min)
  Future<void> renovarBloqueo(String idPaq, String grupoId) async {
    try {
      await supabase.from('Paquetes').update({
        'editando_at': DateTime.now().toIso8601String(),
      }).eq('idPaq', idPaq).eq('GrupoId', grupoId);
    } catch (_) {}
  }

  /// Libera el bloqueo al salir de edición
  Future<void> liberarBloqueo(String idPaq, String grupoId) async {
    try {
      await supabase.from('Paquetes').update({
        'editando_por': null,
        'editando_nom': null,
        'editando_at': null,
      }).eq('idPaq', idPaq).eq('GrupoId', grupoId);
    } catch (_) {}
  }

  // ─── DASHBOARD ────────────────────────────────────────────────

  /// Estadísticas agrupadas por lugar para un grupo dado
  Future<List<Map<String, dynamic>>> obtenerResumenPorLugar(
      String grupoId) async {
    final data = await supabase
        .from('Paquetes')
        .select('LugarId, Peso, Total, StatusP')
        .eq('GrupoId', grupoId);

    final Map<String, Map<String, dynamic>> agrupado = {};
    for (final row in data) {
      final lid = row['LugarId'] as String;
      agrupado.putIfAbsent(lid, () => {
            'lugarId': lid,
            'cantidad': 0,
            'peso': 0.0,
            'total': 0.0,
            'entregados': 0,
          });
      agrupado[lid]!['cantidad'] = (agrupado[lid]!['cantidad'] as int) + 1;
      agrupado[lid]!['peso'] =
          (agrupado[lid]!['peso'] as double) + ((row['Peso'] ?? 0) as num).toDouble();
      agrupado[lid]!['total'] =
          (agrupado[lid]!['total'] as double) + ((row['Total'] ?? 0) as num).toDouble();
      if (row['StatusP'] == 4) {
        agrupado[lid]!['entregados'] =
            (agrupado[lid]!['entregados'] as int) + 1;
      }
    }
    return agrupado.values.toList()
      ..sort((a, b) =>
          (b['cantidad'] as int).compareTo(a['cantidad'] as int));
  }

  /// Distribución de estatus para un grupo
  Future<Map<int, int>> obtenerDistribucionEstatus(String grupoId) async {
    final data = await supabase
        .from('Paquetes')
        .select('StatusP')
        .eq('GrupoId', grupoId);

    final Map<int, int> dist = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0};
    for (final row in data) {
      final s = (row['StatusP'] as int?) ?? 0;
      if (dist.containsKey(s)) dist[s] = dist[s]! + 1;
    }
    return dist;
  }

  /// Últimos N paquetes agregados en un grupo
  Future<List<Map<String, dynamic>>> obtenerUltimosPaquetes(
      String grupoId, {int limit = 6}) async {
    final data = await supabase
        .from('Paquetes')
        .select('idPaq, LugarId, ClienteNom, TelCli, StatusP, fotsPaq')
        .eq('GrupoId', grupoId)
        .order('idPaq', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(data);
  }

  /// Resumen de todos los grupos activos (para vista global)
  Future<List<Map<String, dynamic>>> obtenerResumenGruposActivos() async {
    final grupos = await supabase
        .from('Grupos')
        .select('IdGrupo, NombreGrup, FechIni, FechFin')
        .eq('status', 1)
        .order('FecCrea', ascending: false);

    final List<Map<String, dynamic>> resultado = [];
    for (final g in grupos) {
      final id = g['IdGrupo'] as String;
      final data = await supabase
          .from('Paquetes')
          .select('Peso, Total, StatusP')
          .eq('GrupoId', id);
      resultado.add({
        'IdGrupo': id,
        'NombreGrup': g['NombreGrup'],
        'FechIni': g['FechIni'],
        'FechFin': g['FechFin'],
        'cantidad': data.length,
        'peso': data.fold<double>(0, (s, e) => s + ((e['Peso'] ?? 0) as num).toDouble()),
        'total': data.fold<double>(0, (s, e) => s + ((e['Total'] ?? 0) as num).toDouble()),
        'empaquetados': data.where((e) => e['StatusP'] == 3).length,
        'entregados': data.where((e) => e['StatusP'] == 4).length,
      });
    }
    return resultado;
  }

  // ─── STATUS Y APROBACIÓN ──────────────────────────────────────

  /// Cambia a "Capturando" (2) si está en "Recogido" (1)
  Future<void> iniciarCaptura(String idPaq, String grupoId) async {
    try {
      await supabase
          .from('Paquetes')
          .update({'StatusP': 2})
          .eq('idPaq', idPaq)
          .eq('GrupoId', grupoId)
          .eq('StatusP', 1); // solo si está en Recogido
    } catch (_) {}
  }

  /// Marca como Pendiente (3) al terminar captura
  Future<void> marcarPendiente(String idPaq, String grupoId) async {
    await supabase
        .from('Paquetes')
        .update({'StatusP': 3, 'editando_por': null, 'editando_nom': null, 'editando_at': null})
        .eq('idPaq', idPaq)
        .eq('GrupoId', grupoId);
  }

  /// Admin aprueba → Empaquetado (4) + registra quién revisó
  Future<void> aprobarPaquete({
    required String idPaq,
    required String grupoId,
    required String userId,
    required String userNom,
  }) async {
    await supabase.from('Paquetes').update({
      'StatusP': 4,
      'revisadoPor': userId,
      'revisadoNom': userNom,
      'revisadoAt': DateTime.now().toIso8601String(),
    }).eq('idPaq', idPaq).eq('GrupoId', grupoId);
  }


  // ─── DESTINO DEL VIAJE ────────────────────────────────────────

  Future<int> contarPaquetesDeGrupo(String grupoId) async {
    final data = await supabase
        .from('Paquetes')
        .select('idPaq')
        .eq('GrupoId', grupoId);
    return (data as List).length;
  }

  /// Cambia el destino (MX/US). El servidor lo rechaza si el viaje ya tiene paquetes.
  Future<void> cambiarDestinoGrupo(String grupoId, String destino) async {
    await supabase
        .from('Grupos')
        .update({'destino': destino}).eq('IdGrupo', grupoId);
  }
  // ─── MODO BODEGA ──────────────────────────────────────────────

  Future<void> activarModoBodega(String grupoId) async {
    await supabase.from('Grupos').update({
      'modoBodega': true,
      'bodegaActivadoAt': DateTime.now().toIso8601String(),
    }).eq('IdGrupo', grupoId);
  }

  Future<void> desactivarModoBodega(String grupoId) async {
    await supabase.from('Grupos').update({
      'modoBodega': false,
      'bodegaActivadoAt': null,
    }).eq('IdGrupo', grupoId);
  }

  // ─── RESUMEN ──────────────────────────────────────────────────

  Future<Map<String, dynamic>> obtenerResumenPaquetes({
    required String grupoId,
    String? lugarId,
  }) async {
    var consulta = supabase.from('Paquetes').select('Peso, Total, StatusP');
    consulta = consulta.eq('GrupoId', grupoId);
    if (lugarId != null && lugarId.isNotEmpty) {
      consulta = consulta.eq('LugarId', lugarId);
    }
    final data = await consulta;
    final totalPaquetes = data.length;
    final sumaPeso =
        data.fold<double>(0, (sum, e) => sum + ((e['Peso'] ?? 0) as num).toDouble());
    final sumaTotal =
        data.fold<double>(0, (sum, e) => sum + ((e['Total'] ?? 0) as num).toDouble());
    final empaquetados =
        data.where((e) => e['StatusP'] == 3).length;
    return {
      'cantidad': totalPaquetes,
      'peso': sumaPeso,
      'total': sumaTotal,
      'empaquetados': empaquetados,
    };
  }

  // ─── STORAGE ──────────────────────────────────────────────────

  Future<String> subirImagenesYObtenerCadena(
      String paqueteId, List<XFile> imagenes) async {
    List<String> urls = [];
    for (XFile imagen in imagenes) {
      final nombreArchivo =
          '${DateTime.now().millisecondsSinceEpoch}_${imagen.name}';
      final ruta = 'fotos/$paqueteId/$nombreArchivo';
      try {
        final bytes = await imagen.readAsBytes();
        await supabase.storage.from('fotos').uploadBinary(
              ruta,
              bytes,
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                upsert: true, // sobreescribir si ya existe
              ),
            );
        final url = supabase.storage.from('fotos').getPublicUrl(ruta);
        urls.add(url);
      } catch (e) {
        debugPrint('❌ Error subiendo foto "$ruta": $e');
        rethrow; // propagar para que la UI lo muestre
      }
    }
    return urls.join(',');
  }
}
