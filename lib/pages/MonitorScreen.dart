import 'dart:async';
import 'package:flutter/material.dart';
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/services/supabase_config.dart';
import 'package:paqueteapp/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Monitor en vivo de un viaje: lista de paquetes en tabla, contadores por
/// status, estado del modo bodega y cambio de status directo en la nube.
/// Pensado para pantalla ancha (web / tablet); sin fotos ni captura.
class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  final _svc = SupabaseService();

  List<Grupo> _grupos = [];
  Grupo? _grupo;
  Map<String, Lugar> _lugares = {};
  List<Paquete> _paquetes = [];

  int? _statusFiltro;
  String? _lugarFiltro;
  String _busqueda = '';

  bool _cargando = true;
  String? _error;
  bool _enVivo = false;
  DateTime? _ultima;

  RealtimeChannel? _canal;
  Timer? _debounce;
  Timer? _reloj; // refresca la cuenta regresiva de la bodega

  @override
  void initState() {
    super.initState();
    _iniciar();
    _suscribir();
    _reloj = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _reloj?.cancel();
    final c = _canal;
    if (c != null) SupabaseConfig.client.removeChannel(c);
    super.dispose();
  }

  // ─── DATOS ────────────────────────────────────────────────────

  Future<void> _iniciar() async {
    try {
      final lugares = await _svc.obtenerLugares();
      _lugares = {for (final l in lugares) l.idClav: l};
      await _cargarGrupos();
      await _cargarPaquetes();
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo cargar: $e');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _cargarGrupos() async {
    final grupos = await _svc.obtenerGruposActivos();
    if (!mounted) return;
    setState(() {
      _grupos = grupos;
      if (grupos.isEmpty) {
        _grupo = null;
      } else {
        _grupo = grupos.firstWhere(
          (g) => g.idGrupo == _grupo?.idGrupo,
          orElse: () => grupos.first,
        );
      }
    });
  }

  Future<void> _cargarPaquetes() async {
    final g = _grupo;
    if (g == null) {
      if (mounted) setState(() => _paquetes = []);
      return;
    }
    final lista = await _svc.obtenerPaquetes(grupoId: g.idGrupo);
    lista.sort((a, b) => a.idPaq.compareTo(b.idPaq));
    if (!mounted) return;
    setState(() {
      _paquetes = lista;
      _ultima = DateTime.now();
    });
  }

  void _suscribir() {
    _canal = SupabaseConfig.client
        .channel('monitor-web')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'Paquetes',
          callback: (p) {
            final g = (p.newRecord['GrupoId'] ?? p.oldRecord['GrupoId'])
                ?.toString();
            if (g != null && g != _grupo?.idGrupo) return;
            _recargarPronto(grupos: false);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'Grupos',
          callback: (_) => _recargarPronto(grupos: true),
        )
        .subscribe((status, _) {
          if (mounted) {
            setState(() => _enVivo = status == RealtimeSubscribeStatus.subscribed);
          }
        });
  }

  void _recargarPronto({required bool grupos}) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () async {
      try {
        if (grupos) await _cargarGrupos();
        await _cargarPaquetes();
      } catch (_) {}
    });
  }

  Future<void> _cambiarStatus(Paquete p, int nuevo) async {
    if (nuevo == p.statusP) return;
    final anterior = p.statusP;
    final msg = ScaffoldMessenger.of(context);
    _reemplazar(p.idPaq, (x) => x.copyWith(statusP: nuevo)); // optimista
    try {
      await _svc.cambiarStatusPaquete(p.idPaq, p.grupoId, nuevo);
    } catch (e) {
      _reemplazar(p.idPaq, (x) => x.copyWith(statusP: anterior));
      msg.showSnackBar(SnackBar(
        content: Text('No se pudo cambiar el status de ${p.idPaq}: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  void _reemplazar(String idPaq, Paquete Function(Paquete) f) {
    setState(() {
      _paquetes = [for (final x in _paquetes) x.idPaq == idPaq ? f(x) : x];
    });
  }

  // ─── CÁLCULOS ─────────────────────────────────────────────────

  List<Paquete> get _filtrados {
    final q = _busqueda.toLowerCase();
    return _paquetes.where((p) {
      if (_statusFiltro != null && p.statusP != _statusFiltro) return false;
      if (_lugarFiltro != null && p.lugarId != _lugarFiltro) return false;
      if (q.isEmpty) return true;
      return p.clienteNom.toLowerCase().contains(q) ||
          p.telCli.contains(q) ||
          p.idPaq.toLowerCase().contains(q) ||
          p.nombreEnvia.toLowerCase().contains(q);
    }).toList();
  }

  Color _color(int status) =>
      Color(Paquete.statusColor[status] ?? 0xFF90A4AE);

  String _nombreLugar(String id) => _lugares[id]?.nombre ?? id;

  // ─── UI ───────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    FilledButton(
                        onPressed: () {
                          setState(() {
                            _cargando = true;
                            _error = null;
                          });
                          _iniciar();
                        },
                        child: const Text('Reintentar')),
                  ]),
                )
              : _grupos.isEmpty
                  ? const Center(child: Text('No hay viajes activos'))
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        _encabezado(),
                        const SizedBox(height: 10),
                        _contadores(),
                        const SizedBox(height: 10),
                        _filtros(),
                        const SizedBox(height: 8),
                        Expanded(child: _tabla()),
                        _pie(),
                      ]),
                    ),
    );
  }

  Widget _encabezado() {
    final g = _grupo!;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 280,
          child: DropdownButtonFormField<String>(
            value: g.idGrupo,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Viaje',
                isDense: true,
                border: OutlineInputBorder()),
            items: [
              for (final x in _grupos)
                DropdownMenuItem(
                    value: x.idGrupo,
                    child: Text('${x.nombreGrup}  →${x.destino}',
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) async {
              setState(() {
                _grupo = _grupos.firstWhere((x) => x.idGrupo == v);
                _paquetes = [];
                _statusFiltro = null;
                _lugarFiltro = null;
              });
              await _cargarPaquetes();
            },
          ),
        ),
        _chip(
          g.destino == 'US' ? 'Destino US' : 'Destino MX',
          Icons.flag_outlined,
          Colors.blue.shade700,
        ),
        _chip(
          g.modoBodega
              ? 'Bodega · ${g.minutosRestantesBodega} min'
              : 'Bodega apagada',
          Icons.warehouse,
          g.modoBodega
              ? (g.bodegaProximaAVencer ? Colors.orange : Colors.green)
              : Colors.grey,
        ),
        _chip(_enVivo ? 'En vivo' : 'Sin conexión en vivo',
            _enVivo ? Icons.circle : Icons.cloud_off,
            _enVivo ? Colors.green : Colors.red),
        if (_ultima != null)
          Text(
            'Actualizado ${_ultima!.hour.toString().padLeft(2, '0')}:'
            '${_ultima!.minute.toString().padLeft(2, '0')}:'
            '${_ultima!.second.toString().padLeft(2, '0')}',
            style: const TextStyle(fontSize: 11, color: Colors.black45),
          ),
        IconButton(
          tooltip: 'Recargar',
          icon: const Icon(Icons.refresh),
          onPressed: () async {
            await _cargarGrupos();
            await _cargarPaquetes();
          },
        ),
      ],
    );
  }

  Widget _chip(String texto, IconData icono, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icono, size: 14, color: color),
          const SizedBox(width: 6),
          Text(texto,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: color)),
        ]),
      );

  Widget _contadores() {
    final conteo = <int, int>{};
    for (final p in _paquetes) {
      conteo[p.statusP] = (conteo[p.statusP] ?? 0) + 1;
    }
    return SizedBox(
      height: 64,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        _tarjetaStatus(null, 'Todos', _paquetes.length, Colors.blueGrey),
        for (final e in Paquete.statusNom.entries)
          _tarjetaStatus(e.key, e.value, conteo[e.key] ?? 0, _color(e.key)),
      ]),
    );
  }

  Widget _tarjetaStatus(int? status, String nombre, int n, Color color) {
    final activo = _statusFiltro == status;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _statusFiltro = status),
        child: Container(
          width: 112,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: activo ? color : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: activo ? 2 : 1),
          ),
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$n',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: activo ? Colors.white : color)),
                Text(nombre,
                    style: TextStyle(
                        fontSize: 11,
                        color: activo ? Colors.white : Colors.black54)),
              ]),
        ),
      ),
    );
  }

  Widget _filtros() {
    final lugaresEnViaje = {for (final p in _paquetes) p.lugarId}.toList()
      ..sort();
    return Wrap(spacing: 10, runSpacing: 8, children: [
      SizedBox(
        width: 300,
        child: TextField(
          decoration: const InputDecoration(
            hintText: 'Buscar cliente, teléfono, remitente o clave',
            prefixIcon: Icon(Icons.search, size: 18),
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _busqueda = v),
        ),
      ),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String?>(
          value: lugaresEnViaje.contains(_lugarFiltro) ? _lugarFiltro : null,
          isExpanded: true,
          decoration: const InputDecoration(
              labelText: 'Lugar',
              isDense: true,
              border: OutlineInputBorder()),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Todos')),
            for (final id in lugaresEnViaje)
              DropdownMenuItem<String?>(
                  value: id, child: Text(_nombreLugar(id))),
          ],
          onChanged: (v) => setState(() => _lugarFiltro = v),
        ),
      ),
    ]);
  }

  Widget _tabla() {
    final lista = _filtrados;
    if (lista.isEmpty) {
      return const Center(child: Text('Sin paquetes con estos filtros'));
    }
    return Card(
      margin: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, c) => Scrollbar(
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: c.maxWidth),
                child: DataTable(
                  headingRowHeight: 38,
                  dataRowMinHeight: 40,
                  dataRowMaxHeight: 52,
                  columnSpacing: 18,
                  columns: const [
                    DataColumn(label: Text('Clave')),
                    DataColumn(label: Text('Cliente')),
                    DataColumn(label: Text('Lugar')),
                    DataColumn(label: Text('Remitente')),
                    DataColumn(label: Text('Artículos extra')),
                    DataColumn(label: Text('Peso'), numeric: true),
                    DataColumn(label: Text('Total'), numeric: true),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: [for (final p in lista) _fila(p)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  DataRow _fila(Paquete p) {
    final items = (p.productos ?? [])
        .whereType<Map>()
        .map((e) => '${e['cantidad'] ?? 0} × ${e['nombre'] ?? ''}')
        .toList();
    final editando = p.estaEditandose();
    return DataRow(cells: [
      DataCell(Text(p.idPaq,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
      DataCell(Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.clienteNom, style: const TextStyle(fontSize: 12)),
            Text(p.telCli,
                style: const TextStyle(fontSize: 10, color: Colors.black45)),
          ])),
      DataCell(Text(_nombreLugar(p.lugarId),
          style: const TextStyle(fontSize: 12))),
      DataCell(Text(p.nombreEnvia, style: const TextStyle(fontSize: 12))),
      DataCell(Tooltip(
        message: items.isEmpty ? 'Sin artículos' : items.join('\n'),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('${items.length}', style: const TextStyle(fontSize: 12)),
          if (editando) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'Editando: ${p.editandoNom ?? ''}',
              child: const Icon(Icons.edit, size: 14, color: Colors.orange),
            ),
          ],
        ]),
      )),
      DataCell(Text(p.peso.toStringAsFixed(1),
          style: const TextStyle(fontSize: 12))),
      DataCell(Text('\$${p.total.toStringAsFixed(2)}',
          style: const TextStyle(fontSize: 12))),
      DataCell(_selectorStatus(p)),
    ]);
  }

  Widget _selectorStatus(Paquete p) {
    final color = _color(p.statusP);
    return PopupMenuButton<int>(
      tooltip: 'Cambiar status',
      onSelected: (v) => _cambiarStatus(p, v),
      itemBuilder: (_) => [
        for (final e in Paquete.statusNom.entries)
          PopupMenuItem(
            value: e.key,
            child: Row(children: [
              Icon(Icons.circle, size: 10, color: _color(e.key)),
              const SizedBox(width: 8),
              Text(e.value),
              if (e.key == p.statusP) ...[
                const Spacer(),
                const Icon(Icons.check, size: 14),
              ],
            ]),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(Paquete.statusNom[p.statusP] ?? '${p.statusP}',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: color)),
          Icon(Icons.arrow_drop_down, size: 16, color: color),
        ]),
      ),
    );
  }

  Widget _pie() {
    final lista = _filtrados;
    final peso = lista.fold<double>(0, (s, p) => s + p.peso);
    final total = lista.fold<double>(0, (s, p) => s + p.total);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Text(
          '${lista.length} paquete(s)   ·   ${peso.toStringAsFixed(1)} kg   ·   '
          '\$${total.toStringAsFixed(2)}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ]),
    );
  }
}
