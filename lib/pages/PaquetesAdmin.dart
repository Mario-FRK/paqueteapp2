import 'package:flutter/material.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/pages/CompletarPaq.dart';
import 'package:paqueteapp/providers/preferen_usr.dart';
import 'package:paqueteapp/services/supabase_service.dart';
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

  @override
  void initState() {
    super.initState();
    _cargarDatosIniciales();
    _cargarMiUsuario();
  }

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
          : _paquetes.where((p) =>
              p.clienteNom.toLowerCase().contains(_busqueda) ||
              p.telCli.contains(_busqueda)).toList();
      agruparPaquetesPorLugar();
    });
  }

  Future<void> _cargarLugaresDesdeDB() async {
    final data = await SupabaseService().obtenerLugares();

    final soloActivosUS =
        data.where((lugar) => lugar.statuslug && lugar.pais == 'US').toList();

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
    final lugarClave = (_lugarSeleccionado?.idClav == 'TODOS')
        ? null
        : _lugarSeleccionado?.idClav;

    final resultado = await SupabaseService().obtenerPaquetes(
      grupoId: _grupoSeleccionado!,
      lugarId: lugarClave,
    );

    setState(() {
      _paquetes = resultado;
      _paquetesFiltrados = _busqueda.isEmpty
          ? List.from(resultado)
          : resultado.where((p) =>
              p.clienteNom.toLowerCase().contains(_busqueda) ||
              p.telCli.contains(_busqueda)).toList();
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
    final grupos = await SupabaseService().obtenerGruposDropdown();
    setState(() {
      _gruposDropdown = grupos;
      if (_gruposDropdown.isNotEmpty) {
        _grupoSeleccionado = _gruposDropdown.first['IdGrupo'].toString();
      }
    });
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
        Text("$label: ",
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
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
          statuslug: true),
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
          statuslug: true),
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
                title: const Text('Aprobar → Empaquetado',
                    style: TextStyle(
                        color: Colors.green, fontWeight: FontWeight.bold)),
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
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('✓ Paquete aprobado y empaquetado'),
                      backgroundColor: Colors.green,
                    ));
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
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Estatus — ${paquete.idPaq}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: statusMap.entries.map((entry) {
            final seleccionado = entry.key == paquete.statusP;
            return ListTile(
              leading: Icon(
                seleccionado ? Icons.radio_button_checked : Icons.radio_button_off,
                color: seleccionado ? Colors.green : null,
              ),
              title: Text(entry.value),
              onTap: () async {
                Navigator.pop(ctx);
                await SupabaseService().cambiarStatusPaquete(
                  paquete.idPaq,
                  paquete.grupoId,
                  entry.key,
                );
                _cargarPaquetes();
                _cargarResumen();
              },
            );
          }).toList(),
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
              child: Text('${fotos.length} foto(s) — desliza para ver más',
                  style: const TextStyle(color: Colors.grey, fontSize: 12)),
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
    _cargarPaquetes();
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
                        print('Seleccionado: $_grupoSeleccionado');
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
                        .where((lugar) =>
                            lugar.statuslug &&
                            lugar.pais == 'US') // solo activos y país US
                        .map((lugar) => DropdownMenuItem<Lugar>(
                              value: lugar,
                              child: Text(
                                lugar.nombre,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ))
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
            const SizedBox(height: 1),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      setState(() {
                        _cargarResumen();
                        _cargarPaquetes();
                      });
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text("Actualizar"),
                  ),
                ),
              ],
            ),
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
                      horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(vertical: 2, horizontal: 5),
                    color: getColorContainer(), // 👈 dinámico
                    child: Row(
                      children: [
                        Expanded(
                          child: _datoResumen(
                              "Paquetes", resumen['cantidad'].toString()),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _datoResumen(
                                "Peso", resumen['peso'].toString())),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _datoResumen(
                                "Total ", resumen['total'].toString())),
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
                              fontWeight: FontWeight.bold, fontSize: 16),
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
                          final enEdicion =
                              paquete.estaEditandose(miUserId: _miUserId);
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
                                    horizontal: 4, vertical: 4),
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
                                        Text(paquete.idPaq,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            )),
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
                                                  path: paquete.telCli);
                                              launchUrl(uri);
                                            },
                                            child: Text(
                                              paquete.telCli,
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.lightBlueAccent),
                                            ),
                                          ),
                                        ),
                                        // Icono foto
                                        if ((paquete.fotsPaq ?? '')
                                            .trim()
                                            .isNotEmpty)
                                          const Icon(Icons.camera_alt,
                                              size: 14, color: Colors.white),
                                        const SizedBox(width: 2),
                                        // Icono bloqueo
                                        if (enEdicion)
                                          const Icon(Icons.lock,
                                              size: 14, color: Colors.orange),
                                        const SizedBox(width: 2),
                                        Text(
                                          statusMap[paquete.statusP] ??
                                              '?',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Colors.white70),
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
            )
          ],
        ),
      ),
    );
  }
}
