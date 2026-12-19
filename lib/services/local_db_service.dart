import 'dart:convert';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Base de datos local SQLite — caché offline para paquetes, grupos y clientes.
class LocalDbService {
  static Database? _db;
  static const _dbName = 'paqueteapp_local.db';
  static const _version = 4; // v4: cola de salida (outbox) + kv_cache

  static Future<Database> get db async {
    _db ??= await _abrirBD();
    return _db!;
  }

  static Future<Database> _abrirBD() async {
    // En web SQLite corre sobre WebAssembly y guarda en IndexedDB del navegador
    // (requiere web/sqlite3.wasm, generado con `dart run sqflite_common_ffi_web:setup`).
    if (kIsWeb) databaseFactory = databaseFactoryFfiWebNoWebWorker;
    final ruta = join(await getDatabasesPath(), _dbName);
    return openDatabase(
      ruta,
      version: _version,
      onCreate: _crearTablas,
      onUpgrade: (db, oldV, newV) async {
        // Migrar de v1 (solo clientes) a v2 (+ paquetes/grupos/pendientes)
        await _crearTablas(db, newV);
        if (oldV == 2) {
          await db.execute(
              "ALTER TABLE grupos_cache ADD COLUMN destino TEXT DEFAULT 'US'");
          await db.execute(
              "ALTER TABLE paquetes_cache ADD COLUMN is_local INTEGER DEFAULT 0");
        }
      },
    );
  }

  static Future<void> _crearTablas(Database db, int version) async {
    // ── Clientes
    await db.execute('''
      CREATE TABLE IF NOT EXISTS clientes_cache (
        idClien   TEXT PRIMARY KEY,
        Nombre    TEXT NOT NULL,
        ClavDest  TEXT,
        Direccion TEXT,
        Telefono  TEXT
      )
    ''');

    // ── Grupos activos (solo status=1)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS grupos_cache (
        IdGrupo       TEXT PRIMARY KEY,
        NombreGrup    TEXT,
        destino       TEXT DEFAULT 'US',
        FechIni       TEXT,
        FechFin       TEXT,
        status        INTEGER,
        modoBodega    INTEGER DEFAULT 0,
        synced_at     TEXT
      )
    ''');

    // ── Paquetes de grupos activos
    await db.execute('''
      CREATE TABLE IF NOT EXISTS paquetes_cache (
        idPaq        TEXT NOT NULL,
        GrupoId      TEXT NOT NULL,
        LugarId      TEXT,
        ClienteNom   TEXT,
        TelCli       TEXT,
        ClienteDir   TEXT,
        Productos    TEXT,
        Observa      TEXT,
        Peso         REAL,
        Total        REAL,
        StatusP      INTEGER,
        NombreEnvia  TEXT,
        TelEnvia     TEXT,
        ClavIdEnvia  TEXT,
        fotsPaq      TEXT,
        editando_nom TEXT,
        revisadoNom  TEXT,
        is_local     INTEGER DEFAULT 0,
        synced_at    TEXT,
        PRIMARY KEY (idPaq, GrupoId)
      )
    ''');

    // ── Cola de status cambiados offline
    await db.execute('''
      CREATE TABLE IF NOT EXISTS status_pendientes (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        idPaq       TEXT NOT NULL,
        grupoId     TEXT NOT NULL,
        nuevoStatus INTEGER NOT NULL,
        creadoAt    TEXT NOT NULL
      )
    ''');

    // ── Cola de salida: paquetes capturados que aún no están en la nube.
    // `payload` guarda todo en JSON (paquete, cliente nuevo, fotos locales).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS outbox_paquetes (
        id        INTEGER PRIMARY KEY AUTOINCREMENT,
        idPaq     TEXT NOT NULL,
        grupoId   TEXT NOT NULL,
        lugarId   TEXT NOT NULL,
        payload   TEXT NOT NULL,
        intentos  INTEGER DEFAULT 0,
        error     TEXT,
        creadoAt  TEXT NOT NULL
      )
    ''');

    // ── Caché genérico clave/valor (lugares, viajes del dropdown...)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS kv_cache (
        clave TEXT PRIMARY KEY,
        valor TEXT
      )
    ''');

    // ── Meta (fechas de sync, etc.)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_meta (
        clave TEXT PRIMARY KEY,
        valor TEXT
      )
    ''');
  }

  // ═══════════════════════════════════════════════════════════════
  // SYNC META
  // ═══════════════════════════════════════════════════════════════

  static Future<DateTime?> obtenerUltimaSync(String clave) async {
    final d = await db;
    final rows = await d.query('sync_meta',
        where: 'clave = ?', whereArgs: [clave]);
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['valor'] as String);
  }

  static Future<void> guardarFechaSync(String clave) async {
    final d = await db;
    await d.insert(
      'sync_meta',
      {'clave': clave, 'valor': DateTime.now().toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<bool> necesitaSync(String clave, {int dias = 3}) async {
    final ultima = await obtenerUltimaSync(clave);
    if (ultima == null) return true;
    return DateTime.now().difference(ultima).inDays >= dias;
  }

  // ═══════════════════════════════════════════════════════════════
  // CLIENTES
  // ═══════════════════════════════════════════════════════════════

  static Future<void> guardarClientes(
      List<Map<String, dynamic>> clientes) async {
    final d = await db;
    final batch = d.batch();
    batch.delete('clientes_cache');
    for (final c in clientes) {
      batch.insert('clientes_cache', {
        'idClien': c['idClien'],
        'Nombre': c['Nombre'] ?? '',
        'ClavDest': c['ClavDest'] ?? '',
        'Direccion': c['Direccion'] ?? '',
        'Telefono': c['Telefono'] ?? '',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    await guardarFechaSync('clientes_sync');
  }

  static Future<List<Map<String, dynamic>>> buscarClientes(
      String query) async {
    if (query.isEmpty) return [];
    final d = await db;
    final q = '%$query%';
    return d.query('clientes_cache',
        where: 'Nombre LIKE ? OR Telefono LIKE ?',
        whereArgs: [q, q],
        orderBy: 'Nombre ASC',
        limit: 30);
  }

  static Future<List<Map<String, dynamic>>> todosLosClientes(
      {String filtro = ''}) async {
    final d = await db;
    if (filtro.isEmpty) {
      return d.query('clientes_cache', orderBy: 'Nombre ASC');
    }
    final q = '%$filtro%';
    return d.query('clientes_cache',
        where: 'Nombre LIKE ? OR Telefono LIKE ?',
        whereArgs: [q, q],
        orderBy: 'Nombre ASC');
  }

  static Future<void> upsertCliente(Map<String, dynamic> c) async {
    final d = await db;
    await d.insert('clientes_cache', {
      'idClien': c['idClien'],
      'Nombre': c['Nombre'] ?? '',
      'ClavDest': c['ClavDest'] ?? '',
      'Direccion': c['Direccion'] ?? '',
      'Telefono': c['Telefono'] ?? '',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<int> contarClientes() async {
    final d = await db;
    final r =
        await d.rawQuery('SELECT COUNT(*) as n FROM clientes_cache');
    return (r.first['n'] as int?) ?? 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // GRUPOS
  // ═══════════════════════════════════════════════════════════════

  static Future<void> guardarGrupos(
      List<Map<String, dynamic>> grupos) async {
    final d = await db;
    final batch = d.batch();
    batch.delete('grupos_cache');
    final now = DateTime.now().toIso8601String();
    for (final g in grupos) {
      batch.insert('grupos_cache', {
        'IdGrupo': g['IdGrupo'],
        'NombreGrup': g['NombreGrup'] ?? '',
        'destino': g['destino'] ?? 'US',
        'FechIni': g['FechIni'] ?? '',
        'FechFin': g['FechFin'] ?? '',
        'status': g['status'] ?? 1,
        'modoBodega': (g['modoBodega'] == true) ? 1 : 0,
        'synced_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  static Future<List<Map<String, dynamic>>> obtenerGruposActivos() async {
    final d = await db;
    return d.query('grupos_cache',
        where: 'status = 1', orderBy: 'FechIni DESC');
  }

  // ═══════════════════════════════════════════════════════════════
  // PAQUETES
  // ═══════════════════════════════════════════════════════════════

  static Future<void> guardarPaquetes(
      List<Map<String, dynamic>> paquetes) async {
    final d = await db;
    final batch = d.batch();
    final now = DateTime.now().toIso8601String();
    for (final p in paquetes) {
      batch.insert('paquetes_cache', {
        'idPaq': p['idPaq'],
        'GrupoId': p['GrupoId'],
        'LugarId': p['LugarId'] ?? '',
        'ClienteNom': p['ClienteNom'] ?? '',
        'TelCli': p['TelCli'] ?? '',
        'ClienteDir': p['ClienteDir'] ?? '',
        'Productos': jsonEncode(p['Productos'] ?? []),
        'Observa': p['Observa'] ?? '',
        'Peso': (p['Peso'] ?? 0).toDouble(),
        'Total': (p['Total'] ?? 0).toDouble(),
        'StatusP': p['StatusP'] ?? 1,
        'NombreEnvia': p['NombreEnvia'] ?? '',
        'TelEnvia': p['TelEnvia'] ?? '',
        'ClavIdEnvia': p['ClavIdEnvia'] ?? '',
        'fotsPaq': p['fotsPaq'] ?? '',
        'editando_nom': p['editando_nom'] ?? '',
        'revisadoNom': p['revisadoNom'] ?? '',
        'synced_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    await guardarFechaSync('paquetes_sync');
  }

  static Future<List<Map<String, dynamic>>> obtenerPaquetes({
    required String grupoId,
    String? lugarId,
  }) async {
    final d = await db;
    String where = 'GrupoId = ?';
    List<dynamic> args = [grupoId];
    if (lugarId != null && lugarId.isNotEmpty) {
      where += ' AND LugarId = ?';
      args.add(lugarId);
    }
    final rows = await d.query('paquetes_cache',
        where: where, whereArgs: args, orderBy: 'idPaq ASC');

    // Deserializar Productos JSON
    return rows.map((r) {
      final m = Map<String, dynamic>.from(r);
      try {
        m['Productos'] = jsonDecode(m['Productos'] as String? ?? '[]');
      } catch (_) {
        m['Productos'] = [];
      }
      return m;
    }).toList();
  }

  /// Actualiza solo el status de un paquete en el caché local
  static Future<void> actualizarStatusLocal(
      String idPaq, String grupoId, int nuevoStatus) async {
    final d = await db;
    await d.update(
      'paquetes_cache',
      {'StatusP': nuevoStatus},
      where: 'idPaq = ? AND GrupoId = ?',
      whereArgs: [idPaq, grupoId],
    );
  }

  static Future<int> contarPaquetesCache() async {
    final d = await db;
    final r = await d
        .rawQuery('SELECT COUNT(*) as n FROM paquetes_cache');
    return (r.first['n'] as int?) ?? 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // COLA DE STATUS PENDIENTES
  // ═══════════════════════════════════════════════════════════════

  static Future<void> encolarCambioStatus({
    required String idPaq,
    required String grupoId,
    required int nuevoStatus,
  }) async {
    final d = await db;
    // Reemplaza si ya existe un cambio pendiente para ese paquete
    await d.delete('status_pendientes',
        where: 'idPaq = ? AND grupoId = ?',
        whereArgs: [idPaq, grupoId]);
    await d.insert('status_pendientes', {
      'idPaq': idPaq,
      'grupoId': grupoId,
      'nuevoStatus': nuevoStatus,
      'creadoAt': DateTime.now().toIso8601String(),
    });
    // Actualiza también el caché local para que la UI lo refleje
    await actualizarStatusLocal(idPaq, grupoId, nuevoStatus);
  }

  static Future<List<Map<String, dynamic>>> obtenerPendientes() async {
    final d = await db;
    return d.query('status_pendientes', orderBy: 'creadoAt ASC');
  }

  static Future<void> eliminarPendiente(int id) async {
    final d = await db;
    await d.delete('status_pendientes', where: 'id = ?', whereArgs: [id]);
  }

  static Future<int> contarPendientes() async {
    final d = await db;
    final r = await d
        .rawQuery('SELECT COUNT(*) as n FROM status_pendientes');
    return (r.first['n'] as int?) ?? 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // PAQUETES PENDIENTES (creados offline)
  // ═══════════════════════════════════════════════════════════════

  static Future<void> guardarPaqueteOffline({
    required String idPaq,
    required String grupoId,
    required Map<String, dynamic> datos,
  }) async {
    final d = await db;
    await d.insert('paquetes_cache', {
      'idPaq': idPaq,
      'GrupoId': grupoId,
      'LugarId': datos['LugarId'] ?? '',
      'ClienteNom': datos['ClienteNom'] ?? '',
      'TelCli': datos['TelCli'] ?? '',
      'ClienteDir': datos['ClienteDir'] ?? '',
      'Productos': jsonEncode(datos['Productos'] ?? []),
      'Observa': datos['Observa'] ?? '',
      'Peso': (datos['Peso'] ?? 0).toDouble(),
      'Total': (datos['Total'] ?? 0).toDouble(),
      'StatusP': datos['StatusP'] ?? 1,
      'NombreEnvia': datos['NombreEnvia'] ?? '',
      'TelEnvia': datos['TelEnvia'] ?? '',
      'ClavIdEnvia': datos['ClavIdEnvia'] ?? '',
      'fotsPaq': datos['fotsPaq'] ?? '',
      'editando_nom': datos['editando_nom'] ?? '',
      'revisadoNom': datos['revisadoNom'] ?? '',
      'is_local': 1, // Marca como local (no sincronizado)
      'synced_at': null,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<List<Map<String, dynamic>>> obtenerPaquetesPendientes() async {
    final d = await db;
    return d.query('paquetes_cache',
        where: 'is_local = 1',
        orderBy: 'synced_at ASC');
  }

  static Future<void> marcarPaqueteComoSincronizado(String idPaq,
      {String? grupoId}) async {
    final d = await db;
    await d.update(
      'paquetes_cache',
      {
        'is_local': 0,
        'synced_at': DateTime.now().toIso8601String(),
      },
      where: grupoId == null ? 'idPaq = ?' : 'idPaq = ? AND GrupoId = ?',
      whereArgs: grupoId == null ? [idPaq] : [idPaq, grupoId],
    );
  }

  /// Quita una fila del caché (p. ej. el id provisional cuando se renumera).
  static Future<void> eliminarPaqueteCache(
      String idPaq, String grupoId) async {
    final d = await db;
    await d.delete('paquetes_cache',
        where: 'idPaq = ? AND GrupoId = ?', whereArgs: [idPaq, grupoId]);
  }

  /// Paquetes del viaje/lugar que hay en el caché (incluye los pendientes).
  static Future<int> contarPaquetesLocales(
      String grupoId, String? lugarId) async {
    final d = await db;
    final conLugar = lugarId != null && lugarId.isNotEmpty;
    final r = await d.rawQuery(
        'SELECT COUNT(*) as n FROM paquetes_cache WHERE GrupoId = ?'
        '${conLugar ? ' AND LugarId = ?' : ''}',
        conLugar ? [grupoId, lugarId] : [grupoId]);
    return (r.first['n'] as int?) ?? 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // COLA DE SALIDA (outbox) — todo paquete nuevo se guarda aquí primero
  // ═══════════════════════════════════════════════════════════════

  static Future<int> encolarPaquete({
    required String idPaq,
    required String grupoId,
    required String lugarId,
    required Map<String, dynamic> payload,
  }) async {
    final d = await db;
    return d.insert('outbox_paquetes', {
      'idPaq': idPaq,
      'grupoId': grupoId,
      'lugarId': lugarId,
      'payload': jsonEncode(payload),
      'intentos': 0,
      'creadoAt': DateTime.now().toIso8601String(),
    });
  }

  static Future<List<Map<String, dynamic>>> obtenerOutbox() async {
    final d = await db;
    return d.query('outbox_paquetes', orderBy: 'id ASC');
  }

  static Future<void> actualizarOutbox(int id,
      {String? idPaq, Map<String, dynamic>? payload}) async {
    final d = await db;
    final vals = <String, Object?>{};
    if (idPaq != null) vals['idPaq'] = idPaq;
    if (payload != null) vals['payload'] = jsonEncode(payload);
    if (vals.isEmpty) return;
    await d.update('outbox_paquetes', vals, where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> marcarOutboxError(int id, String error) async {
    final d = await db;
    await d.rawUpdate(
        'UPDATE outbox_paquetes SET intentos = intentos + 1, error = ? '
        'WHERE id = ?',
        [error, id]);
  }

  static Future<void> eliminarOutbox(int id) async {
    final d = await db;
    await d.delete('outbox_paquetes', where: 'id = ?', whereArgs: [id]);
  }

  static Future<int> contarOutbox({String? grupoId, String? lugarId}) async {
    final d = await db;
    final where = <String>[];
    final args = <Object?>[];
    if (grupoId != null && grupoId.isNotEmpty) {
      where.add('grupoId = ?');
      args.add(grupoId);
    }
    if (lugarId != null && lugarId.isNotEmpty) {
      where.add('lugarId = ?');
      args.add(lugarId);
    }
    final r = await d.rawQuery(
        'SELECT COUNT(*) as n FROM outbox_paquetes'
        '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'}',
        args);
    return (r.first['n'] as int?) ?? 0;
  }

  // ═══════════════════════════════════════════════════════════════
  // CACHÉ CLAVE/VALOR (lugares, viajes del dropdown)
  // ═══════════════════════════════════════════════════════════════

  static Future<void> guardarKv(String clave, Object valor) async {
    final d = await db;
    await d.insert('kv_cache', {'clave': clave, 'valor': jsonEncode(valor)},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<dynamic> leerKv(String clave) async {
    final d = await db;
    final rows =
        await d.query('kv_cache', where: 'clave = ?', whereArgs: [clave]);
    if (rows.isEmpty) return null;
    try {
      return jsonDecode(rows.first['valor'] as String);
    } catch (_) {
      return null;
    }
  }

  /// Cliente por teléfono exacto en el caché local.
  static Future<Map<String, dynamic>?> buscarClientePorTelefonoLocal(
      String tel) async {
    if (tel.trim().isEmpty) return null;
    final d = await db;
    final rows = await d.query('clientes_cache',
        where: 'Telefono = ?', whereArgs: [tel.trim()], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<int> contarPaquetesPendientes() async {
    final d = await db;
    final r = await d.rawQuery(
        'SELECT COUNT(*) as n FROM paquetes_cache WHERE is_local = 1');
    return (r.first['n'] as int?) ?? 0;
  }
}
