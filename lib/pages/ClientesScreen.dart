import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:paqueteapp/models/ClientesModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/services/local_db_service.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class ClientesScreen extends StatefulWidget {
  const ClientesScreen({super.key});

  @override
  State<ClientesScreen> createState() => _ClientesScreenState();
}

class _ClientesScreenState extends State<ClientesScreen> {
  List<Map<String, dynamic>> _clientes = [];
  bool _cargando = true;
  bool _sincronizando = false;
  DateTime? _ultimaSync;
  int _total = 0;
  List<Lugar> _lugares = [];

  final _searchCtrl = TextEditingController();
  String _busqueda = '';

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ─── CARGA ────────────────────────────────────────────────────

  Future<void> _iniciar() async {
    setState(() => _cargando = true);
    // Cargar lugares
    try {
      _lugares = await SupabaseService().obtenerLugares();
    } catch (_) {}

    // Auto-sync si han pasado más de 3 días
    final necesita = await LocalDbService.necesitaSync(
      'clientes_sync',
      dias: 3,
    );
    if (necesita) {
      await _sincronizar(silencioso: true);
    } else {
      await _cargarLocal();
    }
    _ultimaSync = await LocalDbService.obtenerUltimaSync('clientes_sync');
    _total = await LocalDbService.contarClientes();
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _cargarLocal({String filtro = ''}) async {
    final data = await LocalDbService.todosLosClientes(filtro: filtro);
    if (mounted) setState(() => _clientes = data);
  }

  Future<void> _sincronizar({bool silencioso = false}) async {
    if (_sincronizando) return;
    setState(() => _sincronizando = true);
    try {
      final todos = await SupabaseService().descargarTodosLosClientes();
      await LocalDbService.guardarClientes(todos);
      _ultimaSync = DateTime.now();
      _total = todos.length;
      await _cargarLocal(filtro: _busqueda);
      if (!silencioso && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ ${todos.length} clientes sincronizados'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (!silencioso && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al sincronizar: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  void _buscar(String q) {
    setState(() => _busqueda = q);
    _cargarLocal(filtro: q);
  }

  // ─── ALTA / EDICIÓN ──────────────────────────────────────────

  Future<void> _mostrarFormulario({
    Map<String, dynamic>? clienteExistente,
  }) async {
    final nombreCtrl = TextEditingController(
      text: clienteExistente?['Nombre'] ?? '',
    );
    final telCtrl = TextEditingController(
      text: clienteExistente?['Telefono'] ?? '',
    );
    final dirCtrl = TextEditingController(
      text: clienteExistente?['Direccion'] ?? '',
    );
    Lugar? lugarSeleccionado;
    try {
      final clavDest = clienteExistente?['ClavDest'] ?? '';
      if (clavDest.isNotEmpty) {
        lugarSeleccionado =
            _lugares.firstWhere((l) => l.idClav == clavDest);
      }
    } catch (_) {}

    final formKey = GlobalKey<FormState>();
    bool guardando = false;

    final guardado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      clienteExistente == null
                          ? 'Nuevo cliente'
                          : 'Editar cliente',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: nombreCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre completo',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.person_outline, size: 18),
                  ),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: telCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Teléfono (10 dígitos)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.phone, size: 18),
                  ),
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Requerido';
                    if (v.length != 10) return '10 dígitos';
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: dirCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dirección',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.location_on_outlined, size: 18),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Requerida' : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<Lugar>(
                  decoration: const InputDecoration(
                    labelText: 'Destino / Lugar',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.place_outlined, size: 18),
                  ),
                  value: lugarSeleccionado,
                  items: _lugares
                      .where((l) => l.statuslug)
                      .map((l) => DropdownMenuItem<Lugar>(
                            value: l,
                            child: Text('${l.nombre} (${l.pais})'),
                          ))
                      .toList(),
                  onChanged: (val) => setS(() => lugarSeleccionado = val),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: guardando
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setS(() => guardando = true);
                            try {
                              if (clienteExistente == null) {
                                // Nuevo
                                final id = await SupabaseService()
                                    .insertarCliente(
                                      Cliente(
                                        ClienId: '',
                                        ClienNomb: nombreCtrl.text.trim(),
                                        ClienLug: lugarSeleccionado?.idClav ?? '',
                                        ClienDir: dirCtrl.text.trim(),
                                        ClienTel: telCtrl.text,
                                      ),
                                    );
                                if (id == null) {
                                  // Antes se cerraba como si hubiera guardado
                                  throw Exception(
                                      'No se pudo guardar el cliente en el servidor');
                                }
                                await LocalDbService.upsertCliente({
                                  'idClien': id,
                                  'Nombre': nombreCtrl.text.trim(),
                                  'ClavDest': lugarSeleccionado?.idClav ?? '',
                                  'Direccion': dirCtrl.text.trim(),
                                  'Telefono': telCtrl.text,
                                });
                              } else {
                                // Editar
                                await SupabaseService().actualizarCliente(
                                  clienteExistente['idClien'],
                                  nombreCtrl.text.trim(),
                                  dirCtrl.text.trim(),
                                );
                                await LocalDbService.upsertCliente({
                                  ...clienteExistente,
                                  'Nombre': nombreCtrl.text.trim(),
                                  'Direccion': dirCtrl.text.trim(),
                                  'ClavDest': lugarSeleccionado?.idClav ?? clienteExistente['ClavDest'] ?? '',
                                });
                              }
                              if (ctx.mounted) Navigator.pop(ctx, true);
                            } catch (e) {
                              setS(() => guardando = false);
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text('Error: $e'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            }
                          },
                    icon: guardando
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save),
                    label: Text(guardando ? 'Guardando…' : 'Guardar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (guardado == true) {
      await _cargarLocal(filtro: _busqueda);
      _total = await LocalDbService.contarClientes();
      if (mounted) setState(() {});
    }
  }

  // ─── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final diasDesdeSync = _ultimaSync != null
        ? DateTime.now().difference(_ultimaSync!).inDays
        : 999;
    final syncVencida = diasDesdeSync >= 3;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Clientes',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (_ultimaSync != null)
              Text(
                'Local: $_total  ·  Sync hace $diasDesdeSync días',
                style: TextStyle(
                  fontSize: 10,
                  color: syncVencida ? Colors.orange : Colors.black38,
                ),
              ),
          ],
        ),
        actions: [
          // Botón sync
          _sincronizando
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  icon: Icon(
                    Icons.sync,
                    color: syncVencida ? Colors.orange : null,
                  ),
                  tooltip: 'Sincronizar con Supabase',
                  onPressed: _sincronizar,
                ),
        ],
      ),
      body: Column(
        children: [
          // ── Aviso si la sync está vencida
          if (syncVencida && !_sincronizando)
            MaterialBanner(
              backgroundColor: Colors.orange.shade50,
              leading: const Icon(Icons.sync_problem, color: Colors.orange),
              content: Text(
                'La última sincronización fue hace $diasDesdeSync días. '
                'Se recomienda actualizar cada 3 días.',
                style: const TextStyle(fontSize: 12),
              ),
              actions: [
                TextButton(
                  onPressed: _sincronizar,
                  child: const Text('Sincronizar ahora'),
                ),
              ],
            ),

          // ── Buscador
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _buscar,
              decoration: InputDecoration(
                hintText: 'Buscar por nombre o teléfono…',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _busqueda.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          _buscar('');
                        },
                      )
                    : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
          ),

          // ── Contador
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Row(
              children: [
                Text(
                  _busqueda.isEmpty
                      ? '$_total clientes'
                      : '${_clientes.length} resultado(s)',
                  style: const TextStyle(fontSize: 11, color: Colors.black38),
                ),
              ],
            ),
          ),

          // ── Lista
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _clientes.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.people_outline,
                          size: 48,
                          color: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _busqueda.isEmpty
                              ? 'Sin clientes. Sincroniza primero.'
                              : 'Sin resultados para "$_busqueda"',
                          style: const TextStyle(color: Colors.black38),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
                    itemCount: _clientes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (_, i) {
                      final c = _clientes[i];
                      return Card(
                        margin: EdgeInsets.zero,
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: const Color(
                              0xFF0094FC,
                            ).withAlpha(25),
                            child: Text(
                              (c['Nombre'] as String)
                                  .substring(0, 1)
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF0094FC),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          title: Text(
                            c['Nombre'] ?? '',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Row(
                            children: [
                              const Icon(
                                Icons.phone,
                                size: 12,
                                color: Colors.black38,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                c['Telefono'] ?? '',
                                style: const TextStyle(fontSize: 12),
                              ),
                              if ((c['ClavDest'] ?? '').isNotEmpty) ...[
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.location_on,
                                  size: 12,
                                  color: Colors.black38,
                                ),
                                Text(
                                  c['ClavDest'],
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              icon: const Icon(
                                Icons.call_outlined,
                                size: 18,
                                color: Colors.green,
                              ),
                              tooltip: 'Llamar',
                              onPressed: () {
                                final tel = c['Telefono'] as String?;
                                if (tel != null && tel.isNotEmpty) {
                                  launchUrl(Uri(
                                    scheme: 'tel',
                                    path: tel,
                                  ));
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: Colors.black38,
                              ),
                              tooltip: 'Editar',
                              onPressed: () =>
                                  _mostrarFormulario(clienteExistente: c),
                            ),
                          ]),
                          onTap: () => _mostrarFormulario(clienteExistente: c),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _mostrarFormulario(),
        icon: const Icon(Icons.person_add),
        label: const Text('Nuevo cliente'),
      ),
    );
  }
}
