import 'package:flutter/material.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/providers/preferen_usr.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class MenuIni extends StatefulWidget {
  const MenuIni({super.key});
  @override
  State<MenuIni> createState() => _MenuIniState();
}

class _MenuIniState extends State<MenuIni> {
  final _svc = SupabaseService();

  // Datos de grupos
  List<Map<String, dynamic>> _gruposDropdown = [];
  String _grupoSeleccionado = '';

  // Datos del grupo activo
  Map<String, dynamic> _resumen = {};
  Map<int, int> _distribucion = {};
  List<Map<String, dynamic>> _porLugar = [];
  List<Map<String, dynamic>> _ultimos = [];
  List<Lugar> _lugares = [];

  // Resumen de todos los grupos activos
  List<Map<String, dynamic>> _resumenGrupos = [];

  bool _cargando = true;
  String _nombreUsuario = '';

  static const Map<int, String> _statusNom = {
    1: 'Recogido',
    2: 'Capturando',
    3: 'Empaquetado',
    4: 'Entregado',
    5: 'Cancelado',
  };

  static const Map<int, Color> _statusColor = {
    1: Color(0xFF90A4AE),
    2: Color(0xFFFFB300),
    3: Color(0xFF42A5F5),
    4: Color(0xFF66BB6A),
    5: Color(0xFFEF5350),
  };

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final prefs = await PreferencesUsr().getUser();
      final grupos = await _svc.obtenerGruposDropdown();
      final lugares = await _svc.obtenerLugares();
      final resGrupos = await _svc.obtenerResumenGruposActivos();

      String grupoId = _grupoSeleccionado;
      if (grupoId.isEmpty && grupos.isNotEmpty) {
        grupoId = grupos.first['IdGrupo'].toString();
      }

      setState(() {
        _nombreUsuario = prefs['name'] ?? '';
        _gruposDropdown = grupos;
        _grupoSeleccionado = grupoId;
        _lugares = lugares;
        _resumenGrupos = resGrupos;
      });

      if (grupoId.isNotEmpty) await _cargarDatosGrupo(grupoId);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _cargarDatosGrupo(String grupoId) async {
    final results = await Future.wait([
      _svc.obtenerResumenPaquetes(grupoId: grupoId),
      _svc.obtenerDistribucionEstatus(grupoId),
      _svc.obtenerResumenPorLugar(grupoId),
      _svc.obtenerUltimosPaquetes(grupoId),
    ]);

    if (mounted) {
      setState(() {
        _resumen = results[0] as Map<String, dynamic>;
        _distribucion = results[1] as Map<int, int>;
        _porLugar = results[2] as List<Map<String, dynamic>>;
        _ultimos = results[3] as List<Map<String, dynamic>>;
      });
    }
  }

  // ─── HELPERS ──────────────────────────────────────────────────

  Color _hexColor(String hex) {
    hex = hex.replaceAll('#', '');
    if (hex.length == 6) hex = 'FF$hex';
    try {
      return Color(int.parse(hex, radix: 16));
    } catch (_) {
      return Colors.grey;
    }
  }

  String _nombreLugar(String id) {
    try {
      return _lugares.firstWhere((l) => l.idClav == id).nombre;
    } catch (_) {
      return id;
    }
  }

  Color _colorLugar(String id) {
    try {
      return _hexColor(_lugares.firstWhere((l) => l.idClav == id).color);
    } catch (_) {
      return Colors.grey;
    }
  }

  // ─── WIDGETS ──────────────────────────────────────────────────

  Widget _seccion(String titulo, {Widget? accion}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Row(
        children: [
          Text(titulo,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.black54)),
          const Spacer(),
          if (accion != null) accion,
        ],
      ),
    );
  }

  // Tarjeta de KPI principal
  Widget _kpiCard(String label, String valor, IconData icono, Color color) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, color: color, size: 24),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(valor,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: color)),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ),
          ],
        ),
      ),
    );
  }

  // Barra de distribución de estatus
  Widget _barraEstatus() {
    final total = _distribucion.values.fold(0, (a, b) => a + b);
    if (total == 0) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Barra proporcional
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: _distribucion.entries
                .where((e) => e.value > 0)
                .map((e) => Flexible(
                      flex: e.value,
                      child: Container(
                        height: 18,
                        color: _statusColor[e.key],
                      ),
                    ))
                .toList(),
          ),
        ),
        const SizedBox(height: 8),
        // Leyenda
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: _distribucion.entries
              .where((e) => e.value > 0)
              .map((e) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: _statusColor[e.key],
                            shape: BoxShape.circle,
                          )),
                      const SizedBox(width: 4),
                      Text(
                        '${_statusNom[e.key]}: ${e.value}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ))
              .toList(),
        ),
      ],
    );
  }

  // Fila de totales por lugar
  Widget _filaLugar(Map<String, dynamic> dato) {
    final id = dato['lugarId'] as String;
    final color = _colorLugar(id);
    final cantidad = dato['cantidad'] as int;
    final peso = (dato['peso'] as double);
    final total = (dato['total'] as double);
    final entregados = dato['entregados'] as int;
    final pct = cantidad > 0 ? (entregados / cantidad * 100).round() : 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withAlpha(120), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        child: Row(
          children: [
            // Pastilla con color del lugar
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(id,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_nombreLugar(id),
                  style: const TextStyle(fontWeight: FontWeight.w500)),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$cantidad paq.',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                    '${peso.toStringAsFixed(1)} lb  |  \$${total.toStringAsFixed(0)}',
                    style: const TextStyle(
                        fontSize: 11, color: Colors.black54)),
              ],
            ),
            const SizedBox(width: 10),
            // % entregados
            Column(
              children: [
                Text('$pct%',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: pct == 100 ? Colors.green : Colors.black87)),
                const Text('entregado',
                    style:
                        TextStyle(fontSize: 9, color: Colors.black38)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Chip de último paquete
  Widget _chipPaquete(Map<String, dynamic> p) {
    final lid = p['LugarId'] as String? ?? '';
    final color = _colorLugar(lid);
    final status = (p['StatusP'] as int?) ?? 1;
    final tieneFoto = ((p['fotsPaq'] ?? '') as String).isNotEmpty;

    return Container(
      width: 140,
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(
        border: Border.all(color: color.withAlpha(180)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Text(p['idPaq'] ?? '',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12)),
              const Spacer(),
              if (tieneFoto)
                const Icon(Icons.camera_alt, size: 12, color: Colors.grey),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            p['ClienteNom'] ?? '',
            style: const TextStyle(fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: (_statusColor[status] ?? Colors.grey).withAlpha(50),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              _statusNom[status] ?? '?',
              style: TextStyle(
                  fontSize: 10,
                  color: _statusColor[status] ?? Colors.grey,
                  fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // Tarjeta resumen de grupo (para la sección de grupos activos)
  Widget _cardGrupo(Map<String, dynamic> g) {
    final esActual = g['IdGrupo'] == _grupoSeleccionado;
    final cantidad = g['cantidad'] as int;
    final emp = g['empaquetados'] as int;
    final ent = g['entregados'] as int;
    final pct = cantidad > 0 ? (ent / cantidad * 100).round() : 0;

    return GestureDetector(
      onTap: () async {
        setState(() {
          _grupoSeleccionado = g['IdGrupo'];
          _cargando = true;
        });
        await _cargarDatosGrupo(g['IdGrupo']);
        if (mounted) setState(() => _cargando = false);
      },
      child: Container(
        width: 170,
        margin: const EdgeInsets.only(right: 10),
        decoration: BoxDecoration(
          color: esActual
              ? const Color(0xFF0094FC)
              : Colors.white,
          border: Border.all(
            color: esActual
                ? const Color(0xFF0094FC)
                : Colors.grey.shade300,
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: esActual
              ? [
                  BoxShadow(
                      color: const Color(0xFF0094FC).withAlpha(80),
                      blurRadius: 8,
                      offset: const Offset(0, 3))
                ]
              : [],
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(g['NombreGrup'],
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: esActual ? Colors.white : Colors.black87),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text('${g['FechIni']} → ${g['FechFin']}',
                style: TextStyle(
                    fontSize: 10,
                    color: esActual
                        ? Colors.white70
                        : Colors.black38)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _miniStat('$cantidad', 'paq',
                    esActual ? Colors.white : Colors.black87),
                _miniStat('$emp', 'emp',
                    esActual ? Colors.white : Colors.blueAccent),
                _miniStat('$pct%', 'ent',
                    esActual ? Colors.white : Colors.green),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniStat(String val, String label, Color color) {
    return Column(
      children: [
        Text(val,
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 14, color: color)),
        Text(label,
            style: TextStyle(fontSize: 9, color: color.withAlpha(180))),
      ],
    );
  }

  // ─── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cant = _resumen['cantidad'] ?? 0;
    final peso = (_resumen['peso'] ?? 0.0) as double;
    final total = (_resumen['total'] ?? 0.0) as double;
    final emp = (_resumen['empaquetados'] ?? 0) as int;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _cargarTodo,
        child: _cargando
            ? const Center(child: CircularProgressIndicator())
            : CustomScrollView(
                slivers: [
                  // ── AppBar con bienvenida
                  SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Hola, $_nombreUsuario 👋',
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold)),
                                const Text('Resumen de operaciones',
                                    style: TextStyle(
                                        color: Colors.black45,
                                        fontSize: 13)),
                              ],
                            ),
                          ),
                          // Selector de grupo
                          if (_gruposDropdown.isNotEmpty)
                            DropdownButton<String>(
                              value: _grupoSeleccionado.isEmpty
                                  ? null
                                  : _grupoSeleccionado,
                              underline: const SizedBox(),
                              icon: const Icon(Icons.expand_more),
                              style: const TextStyle(
                                  color: Color(0xFF0094FC),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13),
                              items: _gruposDropdown
                                  .map((g) => DropdownMenuItem<String>(
                                        value: g['IdGrupo'].toString(),
                                        child: Text(g['NombreGrup']),
                                      ))
                                  .toList(),
                              onChanged: (val) async {
                                if (val == null) return;
                                setState(() {
                                  _grupoSeleccionado = val;
                                  _cargando = true;
                                });
                                await _cargarDatosGrupo(val);
                                if (mounted) {
                                  setState(() => _cargando = false);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ),

                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        // ── KPIs
                        _seccion('Viaje seleccionado'),
                        LayoutBuilder(
                          builder: (ctx, constraints) {
                            final ratio = constraints.maxWidth > 360 ? 1.7 : 1.4;
                            return GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: ratio,
                          children: [
                            _kpiCard('Paquetes', '$cant',
                                Icons.inventory_2, const Color(0xFF42A5F5)),
                            _kpiCard(
                                'Peso total',
                                '${peso.toStringAsFixed(1)} lb',
                                Icons.scale,
                                const Color(0xFFAB47BC)),
                            _kpiCard(
                                'Total \$',
                                '\$${total.toStringAsFixed(0)}',
                                Icons.attach_money,
                                const Color(0xFF26A69A)),
                            _kpiCard(
                                'Empaquetados',
                                '$emp',
                                Icons.check_circle,
                                const Color(0xFFEF5350)),
                          ],
                        );},
                        ),

                        // ── Barra de estatus
                        _seccion('Distribución de estatus'),
                        _barraEstatus(),

                        // ── Grupos activos
                        if (_resumenGrupos.isNotEmpty) ...[
                          _seccion('Viajes activos'),
                          SizedBox(
                            height: 110,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: _resumenGrupos
                                  .map(_cardGrupo)
                                  .toList(),
                            ),
                          ),
                        ],

                        // ── Por lugar
                        if (_porLugar.isNotEmpty) ...[
                          _seccion('Por destino'),
                          ..._porLugar.map(_filaLugar),
                        ],

                        // ── Últimos paquetes
                        if (_ultimos.isNotEmpty) ...[
                          _seccion('Últimos capturados'),
                          SizedBox(
                            height: 90,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children:
                                  _ultimos.map(_chipPaquete).toList(),
                            ),
                          ),
                        ],

                        const SizedBox(height: 24),
                      ]),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
