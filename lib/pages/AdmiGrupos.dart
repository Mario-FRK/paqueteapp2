import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/services/supabase_config.dart';
import 'package:paqueteapp/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GruposScreen extends StatefulWidget {
  @override
  _GruposScreenState createState() => _GruposScreenState();
}

class _GruposScreenState extends State<GruposScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _claveController = TextEditingController();
  final _nombreController = TextEditingController();
  DateTime? _fechaInicio;
  DateTime? _fechaFin;
  String _destino = 'US';
  String _claveGenerada = '';
  bool _guardando = false;

  List<Grupo> _activos = [];
  List<Grupo> _historico = [];
  bool _cargando = true;
  bool _mostrarHistorico = false; // colapsado por default

  late TabController _tabController;
  Timer? _bodegaTimer;

  // ─── CICLO DE VIDA ────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _cargarTodo();
    _bodegaTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _verificarVencimientoBodega();
    });
    // Tiempo real: si otro usuario (o el servidor al vencer las 5 h) cambia un
    // viaje, la lista y el chip de bodega se actualizan solos.
    _canal = SupabaseConfig.client
        .channel('grupos-admin')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'Grupos',
          callback: (_) {
            _debounceRt?.cancel();
            _debounceRt = Timer(const Duration(milliseconds: 600), () async {
              if (!mounted) return;
              final r = await Future.wait([
                SupabaseService().obtenerGruposActivos(),
                SupabaseService().obtenerGruposHistorico(),
              ]);
              if (mounted) {
                setState(() {
                  _activos = r[0];
                  _historico = r[1];
                });
              }
            });
          },
        )
        .subscribe();
  }

  RealtimeChannel? _canal;
  Timer? _debounceRt;

  @override
  void dispose() {
    _debounceRt?.cancel();
    final canal = _canal;
    if (canal != null) SupabaseConfig.client.removeChannel(canal);
    _tabController.dispose();
    _bodegaTimer?.cancel();
    _claveController.dispose();
    _nombreController.dispose();
    super.dispose();
  }

  // ─── CARGA ────────────────────────────────────────────────────

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final results = await Future.wait([
        SupabaseService().obtenerGruposActivos(),
        SupabaseService().obtenerGruposHistorico(),
      ]);
      if (mounted) {
        setState(() {
          _activos = results[0];
          _historico = results[1];
        });
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  // ─── BODEGA ───────────────────────────────────────────────────

  void _verificarVencimientoBodega() {
    for (final grupo in _activos) {
      if (grupo.bodegaProximaAVencer && mounted) {
        _mostrarAvisoVencimiento(grupo);
      } else if (grupo.bodegaVencida) {
        SupabaseService().desactivarModoBodega(grupo.idGrupo);
        _cargarTodo();
      }
    }
  }

  void _mostrarAvisoVencimiento(Grupo grupo) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.warning_amber_rounded, color: Colors.orange),
          SizedBox(width: 8),
          Text('Modo Bodega por vencer'),
        ]),
        content: Text(
          '${grupo.nombreGrup}\n\n'
          'Se desactivará en ${grupo.minutosRestantesBodega} minutos.\n'
          '¿Deseas extender 5 horas más?',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              SupabaseService().desactivarModoBodega(grupo.idGrupo);
              _cargarTodo();
            },
            child: const Text('Desactivar ahora'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              SupabaseService().activarModoBodega(grupo.idGrupo);
              _cargarTodo();
            },
            child: const Text('Extender 5 horas'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleModoBodega(Grupo grupo) async {
    if (grupo.modoBodega) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Desactivar Modo Bodega'),
          content: Text(
            '¿Desactivar el Modo Bodega para "${grupo.nombreGrup}"?\n\n'
            'Los paqueteros perderán acceso a edición.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Desactivar'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await SupabaseService().desactivarModoBodega(grupo.idGrupo);
        _cargarTodo();
      }
    } else {
      await SupabaseService().activarModoBodega(grupo.idGrupo);
      _cargarTodo();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text('🏭 Modo Bodega activo — ${grupo.nombreGrup} — 5 horas'),
          backgroundColor: Colors.green,
        ));
      }
    }
  }

  // ─── FORMULARIO NUEVO GRUPO ───────────────────────────────────

  Future<void> _seleccionarFecha({required bool esInicio}) async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (fecha != null) {
      setState(() {
        if (esInicio) {
          _fechaInicio = fecha;
          _generarClave();
        } else {
          _fechaFin = fecha;
        }
      });
    }
  }

  void _generarClave() {
    if (_fechaInicio == null) return;
    const meses = [
      'ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN',
      'JUL', 'AGO', 'SEP', 'OCT', 'NOV', 'DIC'
    ];
    final anio = (_fechaInicio!.year % 100).toString().padLeft(2, '0');
    final mes = meses[_fechaInicio!.month - 1];
    final letras = _claveController.text.toUpperCase().padRight(4, 'X');
    setState(() => _claveGenerada = '$anio$mes$letras');
  }

  Future<void> _guardarGrupo() async {
    if (!_formKey.currentState!.validate() ||
        _fechaInicio == null ||
        _fechaFin == null) return;

    setState(() => _guardando = true);
    try {
      final nuevo = Grupo(
        idGrupo: _claveGenerada,
        nombreGrup: _nombreController.text.trim(),
        destino: _destino,
        fechIni: _fechaInicio!,
        fechFin: _fechaFin!,
        status: 1,
        fecCrea: DateTime.now(),
      );
      await SupabaseService().insertarGrupo(nuevo);
      _claveController.clear();
      _nombreController.clear();
      setState(() {
        _fechaInicio = null;
        _fechaFin = null;
        _claveGenerada = '';
      });
      _cargarTodo();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Viaje creado correctamente'),
          backgroundColor: Colors.green,
        ));
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ─── CAMBIO DE STATUS ─────────────────────────────────────────

  void _mostrarOpcionesStatus(Grupo grupo) async {
    final opciones = <int, String>{
      1: 'Activo',
      2: 'Finalizado',
      3: 'Cancelado',
    }..remove(grupo.status); // no mostrar el actual

    final nuevo = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cambiar estado de "${grupo.nombreGrup}"',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...opciones.entries.map((e) => ListTile(
                  leading: Icon(_iconStatus(e.key),
                      color: _colorStatus(e.key)),
                  title: Text(e.value),
                  onTap: () => Navigator.pop(ctx, e.key),
                )),
          ],
        ),
      ),
    );

    if (nuevo != null) {
      await SupabaseService().actualizarStatusGrupo(grupo.idGrupo, nuevo);
      _cargarTodo();
    }
  }

  IconData _iconStatus(int s) {
    switch (s) {
      case 1: return Icons.check_circle_outline;
      case 2: return Icons.archive_outlined;
      case 3: return Icons.cancel_outlined;
      default: return Icons.help_outline;
    }
  }

  Color _colorStatus(int s) {
    switch (s) {
      case 1: return Colors.green;
      case 2: return Colors.blueGrey;
      case 3: return Colors.red;
      default: return Colors.grey;
    }
  }

  String _nombreStatus(int s) {
    switch (s) {
      case 1: return 'Activo';
      case 2: return 'Finalizado';
      case 3: return 'Cancelado';
      default: return '?';
    }
  }

  // ─── WIDGETS ──────────────────────────────────────────────────

  /// Cambia el destino (MX/US) solo si el viaje aún no tiene paquetes:
  /// con paquetes, sus lugares serían del país equivocado.
  Future<void> _cambiarDestino(Grupo grupo) async {
    final svc = SupabaseService();
    final msg = ScaffoldMessenger.of(context);
    try {
      final n = await svc.contarPaquetesDeGrupo(grupo.idGrupo);
      if (n > 0) {
        msg.showSnackBar(SnackBar(
          content: Text(
              'No se puede cambiar el destino: "${grupo.nombreGrup}" ya tiene $n paquete(s).'),
          backgroundColor: Colors.orange,
        ));
        return;
      }
      if (!mounted) return;
      final nuevo = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('Destino de "${grupo.nombreGrup}"'),
          children: [
            for (final d in const ['US', 'MX'])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, d),
                child: Text(
                    '${d == 'US' ? 'Estados Unidos (US)' : 'México (MX)'}'
                    '${d == grupo.destino ? '  ✓' : ''}'),
              ),
          ],
        ),
      );
      if (nuevo == null || nuevo == grupo.destino) return;
      await svc.cambiarDestinoGrupo(grupo.idGrupo, nuevo);
      await _cargarTodo();
    } catch (e) {
      msg.showSnackBar(SnackBar(
        content: Text('No se pudo cambiar el destino: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Widget _chipBodega(Grupo grupo) {
    return GestureDetector(
      onTap: () => _toggleModoBodega(grupo),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: grupo.modoBodega ? Colors.green : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: grupo.modoBodega ? Colors.green : Colors.grey.shade400),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(
            grupo.modoBodega ? Icons.warehouse : Icons.warehouse_outlined,
            size: 14,
            color: grupo.modoBodega ? Colors.white : Colors.black54,
          ),
          const SizedBox(width: 4),
          Text(
            grupo.modoBodega
                ? '${grupo.minutosRestantesBodega}m'
                : 'Bodega',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: grupo.modoBodega ? Colors.white : Colors.black54),
          ),
          if (grupo.bodegaProximaAVencer) ...[
            const SizedBox(width: 4),
            const Icon(Icons.warning_amber_rounded,
                size: 12, color: Colors.orange),
          ],
        ]),
      ),
    );
  }

  Widget _cardGrupo(Grupo grupo, {bool activo = true}) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: activo ? Colors.white : Colors.grey.shade50,
      elevation: activo ? 2 : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onLongPress: () => _mostrarOpcionesStatus(grupo),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            // Indicador color status
            Container(
              width: 4,
              height: 50,
              decoration: BoxDecoration(
                color: _colorStatus(grupo.status),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(grupo.nombreGrup,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: activo ? Colors.black87 : Colors.black45)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _colorStatus(grupo.status).withAlpha(25),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: _colorStatus(grupo.status).withAlpha(80)),
                      ),
                      child: Text(_nombreStatus(grupo.status),
                          style: TextStyle(
                              fontSize: 10,
                              color: _colorStatus(grupo.status),
                              fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    const Icon(Icons.calendar_today,
                        size: 12, color: Colors.black38),
                    const SizedBox(width: 4),
                    Text(
                      '${_fmt(grupo.fechIni)} → ${_fmt(grupo.fechFin)}',
                      style: const TextStyle(
                          fontSize: 12, color: Colors.black54),
                    ),
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    Text('ID: ${grupo.idGrupo}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black38)),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: activo ? () => _cambiarDestino(grupo) : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.blue.shade200),
                        ),
                        child: Text(
                          grupo.destino == 'US' ? '→ US' : '→ MX',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue.shade800),
                        ),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
            if (activo) ...[
              const SizedBox(width: 8),
              _chipBodega(grupo),
            ],
          ]),
        ),
      ),
    );
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/'
      '${(d.year % 100).toString().padLeft(2, '0')}';

  // ─── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: const Text('Viajes / Grupos'),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.local_shipping_outlined, size: 16),
                const SizedBox(width: 6),
                Text('Activos (${_activos.length})'),
              ]),
            ),
            Tab(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.archive_outlined, size: 16),
                const SizedBox(width: 6),
                Text('Historial (${_historico.length})'),
              ]),
            ),
          ],
        ),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                // ── Tab Activos ──────────────────────────────
                RefreshIndicator(
                  onRefresh: _cargarTodo,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    child: Column(children: [
                      // Form nuevo grupo
                      _formNuevoGrupo(),
                      const SizedBox(height: 16),

                      if (_activos.isEmpty)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(children: [
                              Icon(Icons.local_shipping_outlined,
                                  size: 48, color: Colors.grey.shade300),
                              const SizedBox(height: 8),
                              const Text('No hay viajes activos',
                                  style: TextStyle(color: Colors.black38)),
                            ]),
                          ),
                        )
                      else
                        ..._activos.map((g) => _cardGrupo(g, activo: true)),
                    ]),
                  ),
                ),

                // ── Tab Historial ────────────────────────────
                RefreshIndicator(
                  onRefresh: _cargarTodo,
                  child: _historico.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.archive_outlined,
                                  size: 48, color: Colors.grey.shade300),
                              const SizedBox(height: 8),
                              const Text('Sin historial aún',
                                  style: TextStyle(color: Colors.black38)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _historico.length,
                          itemBuilder: (_, i) =>
                              _cardGrupo(_historico[i], activo: false),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _formNuevoGrupo() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withAlpha(12),
              blurRadius: 6,
              offset: const Offset(0, 2))
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Nuevo viaje',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          subtitle: _claveGenerada.isNotEmpty
              ? Text('Clave: $_claveGenerada',
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF0094FC)))
              : null,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Form(
                key: _formKey,
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: TextFormField(
                        controller: _claveController,
                        decoration: const InputDecoration(
                          labelText: 'Clave (hasta 4: letras o números)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(4),
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[a-zA-Z0-9]')),
                        ],
                        textCapitalization: TextCapitalization.characters,
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Requerido' : null,
                        onChanged: (_) => _generarClave(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _nombreController,
                        decoration: const InputDecoration(
                          labelText: 'Nombre del viaje',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Requerido' : null,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _seleccionarFecha(esInicio: true),
                        icon: const Icon(Icons.date_range, size: 15),
                        label: Text(
                          _fechaInicio == null
                              ? 'Fecha inicio'
                              : _fmt(_fechaInicio!),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _seleccionarFecha(esInicio: false),
                        icon: const Icon(Icons.date_range, size: 15),
                        label: Text(
                          _fechaFin == null ? 'Fecha fin' : _fmt(_fechaFin!),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _destino,
                    decoration: const InputDecoration(
                      labelText: 'Destino',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'MX', child: Text('México (MX)')),
                      DropdownMenuItem(value: 'US', child: Text('Estados Unidos (US)')),
                    ],
                    onChanged: (value) => setState(() => _destino = value ?? 'US'),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _guardando ? null : _guardarGrupo,
                      icon: _guardando
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save, size: 18),
                      label: Text(_guardando ? 'Guardando…' : 'Crear viaje'),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
