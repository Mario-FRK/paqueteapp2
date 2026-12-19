import 'package:flutter/foundation.dart';
import 'package:paqueteapp/services/local_db_service.dart';
import 'package:paqueteapp/services/outbox_service.dart';
import 'package:paqueteapp/services/supabase_service.dart';

/// Sincronización entre Supabase y SQLite local.
class SyncService {
  static final _svc = SupabaseService();

  // ─── DESCARGA COMPLETA ────────────────────────────────────────

  /// Descarga grupos activos + todos sus paquetes al caché local.
  /// Llamar cuando hay red, al abrir PaquetesAdmin.
  static Future<SyncResult> sincronizarPaquetes() async {
    try {
      // 1. Grupos activos
      final grupos = await _svc.obtenerGruposActivos();
      await LocalDbService.guardarGrupos(
          grupos.map((g) => g.toMap()..['modoBodega'] = g.modoBodega).toList());

      if (grupos.isEmpty) {
        return SyncResult(paquetes: 0, grupos: 0);
      }

      // 2. Paquetes de cada grupo activo
      int totalPaq = 0;
      for (final grupo in grupos) {
        final paquetes = await _svc.obtenerPaquetesRaw(grupoId: grupo.idGrupo);
        await LocalDbService.guardarPaquetes(paquetes);
        totalPaq += paquetes.length;
      }

      return SyncResult(paquetes: totalPaq, grupos: grupos.length);
    } catch (e) {
      debugPrint('SyncService error: $e');
      rethrow;
    }
  }

  // ─── SUBIDA DE PENDIENTES ─────────────────────────────────────

  /// Aplica todos los cambios de status que quedaron pendientes offline.
  /// Retorna cuántos se sincronizaron exitosamente.
  static Future<int> subirPendientes() async {
    final pendientes = await LocalDbService.obtenerPendientes();
    if (pendientes.isEmpty) return 0;

    int ok = 0;
    for (final p in pendientes) {
      try {
        await _svc.cambiarStatusPaquete(
          p['idPaq'] as String,
          p['grupoId'] as String,
          p['nuevoStatus'] as int,
        );
        await LocalDbService.eliminarPendiente(p['id'] as int);
        ok++;
      } catch (e) {
        debugPrint('Error subiendo pendiente ${p['idPaq']}: $e');
      }
    }
    return ok;
  }

  /// Sync completo: primero sube pendientes, luego descarga datos frescos.
  static Future<FullSyncResult> syncCompleto() async {
    // Primero los paquetes nuevos capturados sin red, luego los cambios de status.
    await OutboxService.sincronizar();
    final subidos = await subirPendientes();
    final descarga = await sincronizarPaquetes();
    return FullSyncResult(
        pendientesSubidos: subidos,
        paquetes: descarga.paquetes,
        grupos: descarga.grupos);
  }
}

class SyncResult {
  final int paquetes;
  final int grupos;
  const SyncResult({required this.paquetes, required this.grupos});
}

class FullSyncResult {
  final int pendientesSubidos;
  final int paquetes;
  final int grupos;
  const FullSyncResult({
    required this.pendientesSubidos,
    required this.paquetes,
    required this.grupos,
  });
}
