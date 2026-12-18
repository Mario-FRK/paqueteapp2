import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:paqueteapp/pages/DetallePaq.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/pages/CompletarPaq.dart';
import 'package:paqueteapp/providers/preferen_usr.dart';
import 'package:paqueteapp/services/local_db_service.dart';
import 'package:paqueteapp/services/supabase_service.dart';
import 'package:paqueteapp/services/sync_service.dart';
import 'package:paqueteapp/services/pdf_service.dart';
import 'package:paqueteapp/services/supabase_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class PaquetesAdmin extends StatefulWidget {
  const PaquetesAdmin({super.key});

  @override
  State<PaquetesAdmin> createState() => _PaquetesAdminState();
}

class _PaquetesAdminState extends State<PaquetesAdmin> {
  List<Map<String, dynamic>> _gruposDropdown = [];
  String _grupoSeleccionado = '';

  Lugar? _lugarSeleccionado;
  String lugClavSelec = '';
  List<Lugar> lugares = [];
  List<Paquete> _paquetes = [];
  List<Paquete> _paquetesFiltrados = [];
  Map<String, List<Paquete>> _paquetesAgrupados = {};

  Map<String, dynamic> resumen = {
    'cantidad': 0,
    'peso': 0,
    'total': 0,
    'empaquetados': 0,
  };

  String _miUserId = '';
  String _miNombre = '';
  String _miRol = '';
  bool get _esAdmin => _miRol == 'Admin';

  final _searchCtrl = TextEditingController();
  String _busqueda = '';

  // Conectividad y última actualización
  bool _hayRed = true;
  DateTime? _ultimaActualizacion;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Grupo? _grupoActualObj;
  List<Grupo> _grupos = [];

  /// País de destino del viaje seleccionado ('US' si aún no hay viaje).
  String get _paisDestino => _grupoActualObj?.destino ?? 'US';
  Timer? _autoRefreshTimer;
  int _pendientes = 0; // cambios offline pendientes de sync

  // Tiempo real (Supabase Realtime)
  RealtimeChannel? _canal;
  Timer? _debounceRealtime;
  bool _realtimeActivo = false;

  @override
  void initState() {
    super.initState();
    _cargarMiUsuario();
    _iniciarConectividad();
    _suscribirRealtime();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _autoRefreshTimer?.cancel();
    _debounceRealtime?.cancel();
    final canal = _canal;
    if (canal != null) SupabaseConfig.client.removeChannel(canal);
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Escucha cambios en Paquetes y Grupos. Cualquier cambio de otro usuario
  /// (nuevo paquete, cambio de status, modo bodega on/off) refresca la lista
  /// en ~1 s sin tener que esperar al temporizador.
  void _suscribirRealtime() {
    final client = SupabaseConfig.client;
    _canal = client
        .channel('paquetes-admin')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'Paquetes',
          callback: (payload) {
            final g = (payload.newRecord['GrupoId'] ??
                payload.oldRecord['GrupoId'])
                ?.toString();
            // Ignora cambios de otros viajes
            if (g != null && g != _grupoSeleccionado) return;
            _programarRefrescoRealtime(recargarGrupos: false);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'Grupos',
          callback: (_) => _programarRefrescoRealtime(recargarGrupos: true),
        )
        .subscribe((status, _) {
          if (!mounted) return;
          setState(() => _realtimeActivo = status == RealtimeSubscribeStatus.subscribed);
          _actualizarAutoRefresh();
        });
  }

  void _programarRefrescoRealtime({required bool recargarGrupos}) {
    _debounceRealtime?.cancel();
    // Junta ráfagas de cambios (p. ej. varios ítems seguidos) en un solo refresco
    _debounceRealtime = Timer(const Duration(milliseconds: 800), () async {
      if (!mounted || !_hayRed || _grupoSeleccionado.isEmpty) return;
      if (recargarGrupos) await _cargarGruposActivos();
      if (!mounted) return;
      _cargarPaquetes();
      _cargarResumen();
      _actualizarAutoRefresh();
    });
  }

  void _actualizarAutoRefresh() {
    _autoRefreshTimer?.cancel();
    final bodegaActiva = _grupoActualObj?.modoBodega ?? false;
    if (bodegaActiva && _hayRed) {
      // Con Realtime activo el timer es solo un respaldo (60 s);
      // si el canal se cayó, vuelve a los 30 s de antes.
      final intervalo =
          _realtimeActivo ? const Duration(seconds: 60) : const Duration(seconds: 30);
      _autoRefreshTimer = Timer.periodic(intervalo, (_) {
        if (mounted && _hayRed) {
          _cargarPaquetes();
          _cargarResumen();
        }
      });
    }
  }

  Future<void> _iniciarConectividad() async {
    // Estado inicial
    final result = await Connectivity().checkConnectivity();
    setState(() => _hayRed = _tieneRed(result));

    if (_hayRed) {
      _cargarDatosIniciales();
    }

    // Escuchar cambios de red
    _connectivitySub = Connectivity().onConnectivityChanged.listen((
      result,
    ) async {
      final antes = _hayRed;
      setState(() => _hayRed = _tieneRed(result));
      if (!antes && _hayRed) {
        // Recuperó red: subir pendientes primero, luego refrescar
        final subidos = await SyncService.subirPendientes();
        if (subidos > 0 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '✓ $subidos cambio(s) sincronizado(s) con el servidor',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }
        _cargarDatosIniciales();
      }
      _actualizarAutoRefresh();
    });
  }

  bool _tieneRed(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);

  Future<void> _cargarMiUsuario() async {
    final prefs = await PreferencesUsr().getUser();
    setState(() {
      _miUserId = prefs['id'] ?? '';
      _miNombre = prefs['name'] ?? '';
      _miRol = prefs['tipo'] ?? '';
    });
  }

  void _filtrar(String query) {
    setState(() {
      _busqueda = query.toLowerCase();
      _paquetesFiltrados = _busqueda.isEmpty
          ? List.from(_paquetes)
          : _paquetes
                .where(
                  (p) =>
                      p.clienteNom.toLowerCase().contains(_busqueda) ||
                      p.telCli.contains(_busqueda),
                )
                .toList();
      agruparPaquetesPorLugar();
    });
  }

  Future<void> _cargarLugaresDesdeDB() async {
    final data = await SupabaseService().obtenerLugares();

    // Se guardan los lugares activos de ambos países; el selector filtra por
    // el destino del viaje elegido (ver _paisDestino).
    final soloActivosUS = data.where((lugar) => lugar.statuslug).toList();

    setState(() {
      lugares = [
        Lugar(
          idClav: 'TODOS',
          nombre: 'Todos',
          pais: 'US',
          precio: 0.0,
          color: '',
          statuslug: true,
        ),
        ...soloActivosUS,
      ];

      _lugarSeleccionado = lugares.first;
    });
  }

  Future<void> _cargarPaquetes() async {
    if (_grupoSeleccionado.isEmpty) return;

    final lugarClave = (_lugarSeleccionado?.idClav == 'TODOS')
        ? null
        : _lugarSeleccionado?.idClav;

    List<Paquete> resultado;

    if (_hayRed) {
      // Con red: descarga de Supabase y actualiza caché
      resultado = await SupabaseService().obtenerPaquetes(
        grupoId: _grupoSeleccionado,
        lugarId: lugarClave,
      );
      // Guardar en caché local para uso offline
      final raw = await SupabaseService().obtenerPaquetesRaw(
        grupoId: _grupoSeleccionado,
        lugarId: lugarClave,
      );
      await LocalDbService.guardarPaquetes(raw);
    } else {
      // Sin red: usa caché local
      final raw = await LocalDbService.obtenerPaquetes(
        grupoId: _grupoSeleccionado,
        lugarId: lugarClave,
      );
      resultado = raw.map((m) => Paquete.fromMap(m)).toList();
    }

    // Contar pendientes
    final pend = await LocalDbService.contarPendientes();

    setState(() {
      _paquetes = resultado;
      _pendientes = pend;
      _paquetesFiltrados = _busqueda.isEmpty
          ? List.from(resultado)
          : resultado
                .where(
                  (p) =>
                      p.clienteNom.toLowerCase().contains(_busqueda) ||
                      p.telCli.contains(_busqueda),
                )
                .toList();
      agruparPaquetesPorLugar();
    });
  }

  void agruparPaquetesPorLugar() {
    _paquetesAgrupados = {};
    for (var paquete in _paquetesFiltrados) {
      final lugarId = paquete.lugarId;
      _paquetesAgrupados.putIfAbsent(lugarId, () => []).add(paquete);
    }

    for (var lista in _paquetesAgrupados.values) {
      lista.sort((a, b) => a.idPaq.compareTo(b.idPaq));
    }
  }

  Future<void> _cargarGruposActivos() async {
    final grupos = await SupabaseService().obtenerGruposActivos();
    setState(() {
      _grupos = grupos;
      _gruposDropdown = grupos
          .map((g) => {'IdGrupo': g.idGrupo, 'NombreGrup': g.nombreGrup})
          .toList();
      if (grupos.isNotEmpty && _grupoSeleccionado.isEmpty) {
        _grupoSeleccionado = grupos.first.idGrupo;
        _grupoActualObj = grupos.first;
      } else if (_grupoSeleccionado.isNotEmpty) {
        // Si ya no hay viajes activos (o el seleccionado se cerró) no se rompe
        _grupoActualObj = grupos.isEmpty
            ? null
            : grupos.firstWhere(
                (g) => g.idGrupo == _grupoSeleccionado,
                orElse: () => grupos.first,
              );
      }
    });
  }

  void _onGrupoChanged(String id, List<Grupo> todosGrupos) {
    setState(() {
      _grupoSeleccionado = id;
      try {
        _grupoActualObj = todosGrupos.firstWhere((g) => g.idGrupo == id);
      } catch (_) {}
    });
    _cargarResumen();
    _cargarPaquetes();
  }

  void _cargarResumen() async {
    final lugarClave = (_lugarSeleccionado?.idClav == 'TODOS')
        ? null
        : _lugarSeleccionado?.idClav;

    final resultado = await SupabaseService().obtenerResumenPaquetes(
      grupoId: _grupoSeleccionado!,
      lugarId: lugarClave,
    );
    setState(() {
      resumen = resultado;
    });
  }

  Widget _datoResumen(String label, String valor) {
    return Row(
      children: [
        Text(
          "$label: ",
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
        Text(valor, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Color getColorContainer() {
    if (_lugarSeleccionado == null || _lugarSeleccionado!.color.isEmpty) {
      return Colors.grey; // default si no hay color
    }
    return hexToColor(_lugarSeleccionado!.color);
  }

  Color obtenerColorLugar(String lugarId) {
    final lugar = lugares.firstWhere(
      (l) => l.idClav == lugarId,
      orElse: () => Lugar(
        idClav: '',
        nombre: '',
        color: '#CCCCCC',
        pais: '',
        precio: 0,
        statuslug: true,
      ),
    );
    return hexToColor(lugar.color);
  }

  String obtenerNombreLugar(String id) {
    final lugar = lugares.firstWhere(
      (l) => l.idClav == id,
      orElse: () => Lugar(
        idClav: '',
        nombre: '',
        color: '#CCCCCC',
        pais: '',
        precio: 0,
        statuslug: true,
      ),
    );
    return lugar.nombre;
  }

  Color hexToColor(String hexColor) {
    hexColor = hexColor.replaceAll('#', '');
    if (hexColor.length == 6) {
      hexColor = 'FF$hexColor'; // agregar opacidad si falta
    }
    return Color(int.parse(hexColor, radix: 16));
  }

  Map<int, String> get statusMap => Paquete.statusNom;

  void _mostrarOpcionesPaquete(BuildContext context, Paquete paquete) {
    final bloqueado = paquete.estaEditandose(miUserId: _miUserId);
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return Wrap(
          children: [
            // Aviso si está bloqueado
            if (bloqueado)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                color: Colors.orange.shade100,
                child: Row(
                  children: [
                    const Icon(Icons.lock, color: Colors.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${paquete.editandoNom ?? "Alguien"} está editando este paquete',
                        style: const TextStyle(color: Colors.orange),
                      ),
                    ),
                  ],
                ),
              ),
            // Ver detalle completo - Generar PDF
            ListTile(
              leading: const Icon(Icons.receipt_long, color: Color(0xFF0094FC)),
              title: const Text('Ver detalle / Imprimir'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DetallePaq(
                      paquete: paquete,
                      nombreLugar: obtenerNombreLugar(paquete.lugarId),
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.list_alt),
              title: const Text('Capturar / Editar artículos'),
              onTap: () async {
                Navigator.pop(context);
                final hubocambios = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CompletarPaq(paquete: paquete),
                  ),
                );
                if (hubocambios == true) {
                  _cargarPaquetes();
                  _cargarResumen();
                }
              },
            ),
            // Aprobar → solo Admin, solo si está Pendiente (3)
            if (_esAdmin && paquete.statusP == 3)
              ListTile(
                leading: const Icon(Icons.verified, color: Colors.green),
                title: const Text(
                  'Aprobar → Empaquetado',
                  style: TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: const Text('Marca como revisado y aprobado'),
                onTap: () async {
                  Navigator.pop(context);
                  await SupabaseService().aprobarPaquete(
                    idPaq: paquete.idPaq,
                    grupoId: paquete.grupoId,
                    userId: _miUserId,
                    userNom: _miNombre,
                  );
                  _cargarPaquetes();
                  _cargarResumen();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('✓ Paquete aprobado y empaquetado'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Cambiar estatus'),
              onTap: () {
                Navigator.pop(context);
                _mostrarCambiarEstatus(paquete);
              },
            ),
            if ((paquete.fotsPaq ?? '').isNotEmpty)
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Ver fotos'),
                onTap: () {
                  Navigator.pop(context);
                  _mostrarFotos(paquete);
                },
              ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Cancelar'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }

  void _mostrarCambiarEstatus(Paquete paquete) {
    // Sin red: paquetero solo puede poner Entregado
    final opcionesPermitidas = _hayRed
        ? statusMap.entries.toList()
        : statusMap.entries.where((e) => e.key == Paquete.sEntregado).toList();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Estatus — ${paquete.idPaq}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_hayRed)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.wifi_off, size: 14, color: Colors.orange),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Sin red — solo puedes marcar como Entregado.\nSe sincronizará al recuperar conexión.',
                        style: TextStyle(fontSize: 11, color: Colors.orange),
                      ),
                    ),
                  ],
                ),
              ),
            ...opcionesPermitidas.map((entry) {
              final seleccionado = entry.key == paquete.statusP;
              return ListTile(
                leading: Icon(
                  seleccionado
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: seleccionado ? Colors.green : null,
                ),
                title: Text(entry.value),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (_hayRed) {
                    await SupabaseService().cambiarStatusPaquete(
                      paquete.idPaq,
                      paquete.grupoId,
                      entry.key,
                    );
                  } else {
                    // Guardar en cola local
                    await LocalDbService.encolarCambioStatus(
                      idPaq: paquete.idPaq,
                      grupoId: paquete.grupoId,
                      nuevoStatus: entry.key,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Cambio guardado — se sincronizará con red',
                          ),
                          backgroundColor: Colors.orange,
                        ),
                      );
                    }
                  }
                  _cargarPaquetes();
                  _cargarResumen();
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _mostrarFotos(Paquete paquete) {
    final fotos = (paquete.fotsPaq ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (fotos.isEmpty) return;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text('Fotos — ${paquete.idPaq}'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            SizedBox(
              height: 300,
              child: PageView.builder(
                itemCount: fotos.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Image.network(
                    fotos[i],
                    fit: BoxFit.contain,
                    loadingBuilder: (_, child, progress) => progress == null
                        ? child
                        : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image, size: 60),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                '${fotos.length} foto(s) — desliza para ver más',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cargarDatosIniciales() async {
    await _cargarGruposActivos();
    await _cargarLugaresDesdeDB();
    _cargarResumen();
    await _cargarPaquetes();
    if (mounted) {
      setState(() => _ultimaActualizacion = DateTime.now());
      _actualizarAutoRefresh();
    }
  }

  // ── Barra de estado (red + bodega + última actualización) ─────
  Widget _barraEstado() {
    final bodegaActiva = _grupoActualObj?.modoBodega ?? false;
    final minBodega = _grupoActualObj?.minutosRestantesBodega ?? 0;
    final porVencer = _grupoActualObj?.bodegaProximaAVencer ?? false;

    String horaTexto;
    if (!_hayRed) {
      horaTexto = 'Sin red';
    } else if (_ultimaActualizacion == null) {
      horaTexto = 'Actualizando…';
    } else {
      final h = _ultimaActualizacion!.hour.toString().padLeft(2, '0');
      final m = _ultimaActualizacion!.minute.toString().padLeft(2, '0');
      horaTexto = 'Actualizado $h:$m';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200),
          top: BorderSide(color: Colors.grey.shade200),
        ),
      ),
      child: Row(
        children: [
          // Indicador de red
          Icon(
            _hayRed ? Icons.wifi : Icons.wifi_off,
            size: 14,
            color: _hayRed ? Colors.green : Colors.red,
          ),
          const SizedBox(width: 4),
          Text(
            horaTexto,
            style: TextStyle(
              fontSize: 11,
              color: _hayRed ? Colors.black54 : Colors.red,
              fontWeight: _hayRed ? FontWeight.normal : FontWeight.bold,
            ),
          ),
          // Chip Modo Bodega si está activo
          if (bodegaActiva) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: porVencer ? Colors.orange.shade50 : Colors.green.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: porVencer ? Colors.orange : Colors.green,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.warehouse,
                    size: 12,
                    color: porVencer ? Colors.orange : Colors.green,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    porVencer
                        ? 'Bodega · ${minBodega}m ⚠'
                        : 'Bodega · auto 30s',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: porVencer ? Colors.orange : Colors.green,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Spacer(),
          // Badge pendientes offline
          if (_pendientes > 0)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.orange,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$_pendientes pendiente${_pendientes > 1 ? 's' : ''}',
                style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          // Botón mini de refresh
          InkWell(
            onTap: _hayRed
                ? () {
                    _cargarResumen();
                    _cargarPaquetes();
                  }
                : null,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.refresh,
                size: 18,
                color: _hayRed ? const Color(0xFF0094FC) : Colors.grey.shade400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget seccionTitulo(String texto) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 2),
      color: const Color.fromARGB(255, 163, 147, 147),
      child: Text(
        texto,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
      ),
    );
  }

  // initState ya definido arriba

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(0),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    padding: const EdgeInsets.all(8),
                    decoration: const InputDecoration(
                      labelText: 'Selecciona un grupo',
                    ),
                    value: _grupoSeleccionado,
                    items: _gruposDropdown.map((grupo) {
                      final id = grupo['IdGrupo'].toString();
                      return DropdownMenuItem<String>(
                        value: id, // 👈 aseguramos que sea String
                        child: Text(grupo['NombreGrup']),
                      );
                    }).toList(),
                    onChanged: (valor) {
                      setState(() {
                        _grupoSeleccionado = valor!;
                        for (final g in _grupos) {
                          if (g.idGrupo == valor) _grupoActualObj = g;
                        }
                        // Otro viaje puede tener otro destino: vuelve a "Todos"
                        if (lugares.isNotEmpty) _lugarSeleccionado = lugares.first;
                        _actualizarAutoRefresh();
                        _cargarResumen();
                        _cargarPaquetes();
                      });
                    },
                    validator: (valor) {
                      if (valor == null || valor.isEmpty) {
                        return 'Selecciona un grupo válido';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: DropdownButtonFormField<Lugar>(
                    padding: const EdgeInsets.all(8),
                    decoration: const InputDecoration(
                      labelText: 'Destino',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    value: _lugarSeleccionado,
                    items: lugares
                        .where(
                          (lugar) =>
                              lugar.idClav == 'TODOS' ||
                              (lugar.statuslug && lugar.pais == _paisDestino),
                        ) // activos y del país de destino del viaje
                        .map(
                          (lugar) => DropdownMenuItem<Lugar>(
                            value: lugar,
                            child: Text(
                              lugar.nombre,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (Lugar? value) {
                      setState(() {
                        _lugarSeleccionado = value;
                        lugClavSelec = _lugarSeleccionado!.idClav;
                        _cargarResumen();
                        _cargarPaquetes();
                      });
                    },
                    validator: (value) {
                      if (value == null) {
                        return 'Selecciona un destino válido';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // ── Barra de estado: red + modo bodega + última actualización
            _barraEstado(),
            const SizedBox(height: 4),
            // ── Buscador
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _filtrar,
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre o teléfono…',
                  hintStyle: const TextStyle(fontSize: 12),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  suffixIcon: _busqueda.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            _filtrar('');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 2,
                      horizontal: 5,
                    ),
                    color: getColorContainer(), // 👈 dinámico
                    child: Row(
                      children: [
                        Expanded(
                          child: _datoResumen(
                            "Paquetes",
                            resumen['cantidad'].toString(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _datoResumen(
                            "Peso",
                            resumen['peso'].toString(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _datoResumen(
                            "Total ",
                            resumen['total'].toString(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Lista en forma de grid
            Expanded(
              child: ListView(
                children: _paquetesAgrupados.entries.map((entry) {
                  final lugarId = entry.key;
                  final paquetesLugar = entry.value;
                  final color = obtenerColorLugar(lugarId);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(1),
                        child: Text(
                          obtenerNombreLugar(lugarId),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: paquetesLugar.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              childAspectRatio: 3,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 1,
                            ),
                        itemBuilder: (_, index) {
                          final paquete = paquetesLugar[index];
                          final enEdicion = paquete.estaEditandose(
                            miUserId: _miUserId,
                          );
                          return Card(
                            color: color,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 3,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () =>
                                  _mostrarOpcionesPaquete(context, paquete),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      children: [
                                        const SizedBox(width: 4),
                                        Expanded(
                                          flex: 3,
                                          child: Text(
                                            paquete.clienteNom,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          paquete.idPaq,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        const SizedBox(width: 4),
                                        Expanded(
                                          flex: 4,
                                          child: InkWell(
                                            onTap: () {
                                              final uri = Uri(
                                                scheme: 'tel',
                                                path: paquete.telCli,
                                              );
                                              launchUrl(uri);
                                            },
                                            child: Text(
                                              paquete.telCli,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.lightBlueAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Icono foto
                                        if ((paquete.fotsPaq ?? '')
                                            .trim()
                                            .isNotEmpty)
                                          const Icon(
                                            Icons.camera_alt,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        const SizedBox(width: 2),
                                        // Icono bloqueo
                                        if (enEdicion)
                                          const Icon(
                                            Icons.lock,
                                            size: 14,
                                            color: Colors.orange,
                                          ),
                                        const SizedBox(width: 2),
                                        Text(
                                          statusMap[paquete.statusP] ?? '?',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Colors.white70,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 1),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Generar PDF de paquete individual ─────────────────────────
  Future<void> _generarPdfPaquete(Paquete paquete) async {
    try {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Generando PDF...')));

      final pdf = pw.Document();
      final nombreLugar = obtenerNombreLugar(paquete.lugarId);

      // Construir página
      pdf.addPage(
        pw.Page(
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // Encabezado
                pw.Text(
                  'MEX EXPRESS',
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 10),

                // Info general
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'Clave: ${paquete.idPaq}',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                        pw.Text(
                          'Lugar: $nombreLugar',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                    pw.Text(
                      '${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
                      style: const pw.TextStyle(fontSize: 10),
                    ),
                  ],
                ),
                pw.SizedBox(height: 15),

                // Destinatario
                pw.Text(
                  'DESTINATARIO',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  paquete.clienteNom,
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(
                  paquete.telCli,
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(
                  paquete.clienteDir,
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.SizedBox(height: 15),

                // Remitente
                pw.Text(
                  'REMITENTE',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  paquete.nombreEnvia,
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(
                  paquete.telEnvia,
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.SizedBox(height: 15),

                // Productos
                pw.Text(
                  'PRODUCTOS',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (paquete.productos != null &&
                    (paquete.productos as List).isNotEmpty)
                  pw.Text(
                    (paquete.productos as List)
                        .map((p) {
                          final cant = p['cantidad'] ?? 1;
                          final nom = p['nombre'] ?? '';
                          return '$cant x $nom';
                        })
                        .join(', '),
                    style: const pw.TextStyle(fontSize: 9),
                  )
                else
                  pw.Text(
                    'Sin productos',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                pw.SizedBox(height: 10),

                // Info adicional
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'Peso: ${paquete.peso} libras',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                    pw.Text(
                      'Total: \$${paquete.total.toStringAsFixed(2)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

      // Usar PdfService
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      await PdfService.generarYAbrirPdf(
        pdf: pdf,
        nombreArchivo: 'paquete_${paquete.idPaq}_$timestamp',
      );

      // Limpiar PDFs antiguos
      PdfService.limpiarPdfsAntiguos();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}
