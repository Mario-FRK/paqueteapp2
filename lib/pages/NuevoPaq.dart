import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:paqueteapp/models/ClientesModel.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/providers/preferen_usr.dart';
import 'package:paqueteapp/services/supabase_service.dart';
import 'package:paqueteapp/widgets/BuscarClienteDialog.dart';

class NuevoPaq extends StatefulWidget {
  const NuevoPaq({super.key});
  @override
  State<NuevoPaq> createState() => _NuevoPaqState();
}

class _NuevoPaqState extends State<NuevoPaq> {
  final _formKey = GlobalKey<FormState>();
  String _userid = '';
  String _paqueteid = '';

  List<Map<String, dynamic>> _gruposDropdown = [];
  String _grupoSeleccionado = '';

  /// País de destino del viaje elegido ('US' por defecto: los viajes
  /// anteriores al campo `destino` iban todos a EE. UU.).
  String get _paisDestino {
    for (final g in _gruposDropdown) {
      if (g['IdGrupo'].toString() == _grupoSeleccionado) {
        return (g['destino'] ?? 'US').toString();
      }
    }
    return 'US';
  }

  /// Los lugares de ORIGEN (donde se recoge) son del país contrario.
  String get _paisOrigen => _paisDestino == 'US' ? 'MX' : 'US';

  Lugar? _lugarSeleccionado;
  String lugClavSelec = '';
  Cliente? clienteSeleccionado;
  bool clienteEsValido = false;
  String clienteid = '';
  String? _lugarEnviaSeleccionado;

  final _nombreController = TextEditingController();
  final _telefController = TextEditingController();
  final _direccController = TextEditingController();
  final _telEnviaController = TextEditingController();
  final _nombreEnviaController = TextEditingController();
  final _observacionesController = TextEditingController();

  Map<String, dynamic> resumen = {'cantidad': 0, 'peso': 0, 'total': 0};
  List<Lugar> lugares = [];
  List<XFile> imagenes = [];
  final ImagePicker _picker = ImagePicker();
  bool _guardando = false;

  // ─── CARGA ────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _cargarDatosIniciales();
    _loadUserData();
  }

  Future<void> _cargarDatosIniciales() async {
    await _cargarGruposActivos();
    await _cargarLugaresDesdeDB();
    _cargarResumen();
  }

  Future<void> _cargarLugaresDesdeDB() async {
    final data = await SupabaseService().obtenerLugares();
    setState(() => lugares = data.where((l) => l.statuslug).toList());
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

  Future<void> _loadUserData() async {
    final userData = await PreferencesUsr().getUser();
    setState(() => _userid = userData['id'] ?? '');
  }

  void _cargarResumen() async {
    final resultado = await SupabaseService().obtenerResumenPaquetes(
      grupoId: _grupoSeleccionado,
      lugarId: _lugarSeleccionado?.idClav,
    );
    setState(() => resumen = resultado);
  }

  // ─── HELPERS ──────────────────────────────────────────────────

  Color get _colorLugar {
    if (_lugarSeleccionado == null || _lugarSeleccionado!.color.isEmpty) {
      return const Color(0xFF0094FC);
    }
    final hex = _lugarSeleccionado!.color.replaceAll('#', '');
    return Color(int.parse(hex.length == 6 ? 'FF$hex' : hex, radix: 16));
  }

  String get _claveGenerada {
    if (_lugarSeleccionado == null) return '---';
    final id = _lugarSeleccionado!.idClav;
    final cantidad = (resumen['cantidad'] ?? 0) as int;
    _paqueteid = '$id${(cantidad + 1).toString().padLeft(3, '0')}';
    return _paqueteid;
  }

  // ─── FOTOS ────────────────────────────────────────────────────

  void _mostrarOpcionesFoto() {
    if (imagenes.length >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Máximo 10 fotos')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.camera_alt),
            title: const Text('Tomar foto'),
            onTap: () {
              Navigator.pop(context);
              _seleccionarFoto(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Elegir de galería'),
            onTap: () {
              Navigator.pop(context);
              _seleccionarFoto(ImageSource.gallery);
            },
          ),
        ]),
      ),
    );
  }

  void _seleccionarFoto(ImageSource source) async {
    final XFile? imagen = await _picker.pickImage(source: source);
    if (imagen != null) setState(() => imagenes.add(imagen));
  }

  // ─── DIÁLOGO CLIENTE DUPLICADO ───────────────────────────────

  Future<String?> _mostrarDialogoDuplicado(
      Map<String, dynamic> existente) async {
    final nombreExistente = existente['Nombre'] ?? '';
    final dirExistente = existente['Direccion'] ?? '';
    final nombreNuevo = _nombreController.text;
    final dirNuevo = _direccController.text;
    final telefono = _telefController.text;

    final hayCambios =
        nombreExistente != nombreNuevo || dirExistente != dirNuevo;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.person_search, color: Colors.orange),
          const SizedBox(width: 8),
          const Text('Teléfono ya registrado'),
        ]),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('El número $telefono ya existe en el sistema.',
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 14),

              // Tabla comparativa
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(8)),
                    ),
                    child: Row(children: const [
                      Expanded(
                          child: Text('Campo',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black54))),
                      Expanded(
                          child: Text('Registrado',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blueGrey))),
                      Expanded(
                          child: Text('Nuevo',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue))),
                    ]),
                  ),
                  const Divider(height: 1),
                  _filaComparacion(
                      'Nombre', nombreExistente, nombreNuevo),
                  const Divider(height: 1),
                  _filaComparacion(
                      'Dirección', dirExistente, dirNuevo),
                ]),
              ),

              if (!hayCambios) ...[
                const SizedBox(height: 10),
                const Row(children: [
                  Icon(Icons.check_circle, size: 14, color: Colors.green),
                  SizedBox(width: 4),
                  Text('Los datos son idénticos',
                      style: TextStyle(
                          fontSize: 12, color: Colors.green)),
                ]),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'mantener'),
            child: const Text('Usar existente'),
          ),
          if (hayCambios)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'actualizar'),
              child: const Text('Actualizar datos'),
            ),
          if (!hayCambios)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'mantener'),
              child: const Text('Continuar'),
            ),
        ],
      ),
    );
  }

  Widget _filaComparacion(String campo, String anterior, String nuevo) {
    final diferente = anterior != nuevo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Text(campo,
              style: const TextStyle(
                  fontSize: 11, color: Colors.black54)),
        ),
        Expanded(
          child: Text(
            anterior.isEmpty ? '—' : anterior,
            style: TextStyle(
                fontSize: 11,
                color: diferente ? Colors.red.shade400 : Colors.black87),
          ),
        ),
        Expanded(
          child: Text(
            nuevo.isEmpty ? '—' : nuevo,
            style: TextStyle(
                fontSize: 11,
                fontWeight:
                    diferente ? FontWeight.bold : FontWeight.normal,
                color:
                    diferente ? Colors.blue.shade700 : Colors.black87),
          ),
        ),
      ]),
    );
  }

  // ─── GUARDAR ──────────────────────────────────────────────────

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _guardando = true);

    try {
      String clienteIdFinal = clienteid;
      if (!clienteEsValido) {
        // Verificar si el teléfono ya existe
        final existente = await SupabaseService()
            .buscarClientePorTelefono(_telefController.text);

        if (existente != null && mounted) {
          // Mostrar diálogo comparativo
          final decision = await _mostrarDialogoDuplicado(existente);
          if (decision == null) return; // canceló

          if (decision == 'actualizar') {
            // Actualizar datos del cliente existente
            await SupabaseService().actualizarCliente(
              existente['idClien'],
              _nombreController.text,
              _direccController.text,
            );
            clienteIdFinal = existente['idClien'];
          } else {
            // Usar cliente existente sin cambios
            clienteIdFinal = existente['idClien'];
          }
          clienteid = clienteIdFinal;
        } else {
          // Nuevo cliente
          final nuevoCliente = Cliente(
            ClienId: '',
            ClienNomb: _nombreController.text,
            ClienLug: lugClavSelec,
            ClienDir: _direccController.text,
            ClienTel: _telefController.text,
          );
          clienteIdFinal =
              await SupabaseService().insertarCliente(nuevoCliente) ?? '';
          if (clienteIdFinal.isEmpty) {
            _snack('Error al registrar cliente', error: true);
            return;
          }
          clienteid = clienteIdFinal;
        }
      }

      String fotos = '';
      if (imagenes.isNotEmpty) {
        try {
          fotos = await SupabaseService()
              .subirImagenesYObtenerCadena(_grupoSeleccionado + _paqueteid, imagenes);
        } catch (e) {
          if (mounted) {
            _snack('Error al subir fotos: $e', error: true);
          }
          return;
        }
      }

      final paquete = Paquete(
        idPaq: _paqueteid,
        grupoId: _grupoSeleccionado,
        lugarId: lugClavSelec,
        creoId: _userid,
        clienteId: clienteid,
        clienteNom: _nombreController.text,
        telCli: _telefController.text,
        clienteDir: _direccController.text,
        productos: [],
        observa: _observacionesController.text,
        peso: 0,
        total: 0,
        statusP: 1,
        clavIdEnvia: _lugarEnviaSeleccionado,
        nombreEnvia: _nombreEnviaController.text,
        telEnvia: _telEnviaController.text,
        fotsPaq: fotos,
      );

      final ok = await SupabaseService().insertarPaquete(paquete);
      if (ok) {
        _resetear();
        _cargarResumen();
        _snack('Paquete guardado ✓');
      } else {
        _snack('Error al guardar', error: true);
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.red : Colors.green,
    ));
  }

  void _resetear() {
    _telefController.clear();
    _nombreController.clear();
    _direccController.clear();
    _telEnviaController.clear();
    _nombreEnviaController.clear();
    _observacionesController.clear();
    clienteid = '';
    clienteEsValido = false;
    setState(() {
      _lugarEnviaSeleccionado = null;
      _lugarSeleccionado = null;
      imagenes.clear();
    });
  }

  // ─── WIDGETS ──────────────────────────────────────────────────

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 3, top: 6),
        child: Text(t,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
                letterSpacing: 0.4)),
      );

  InputDecoration _deco(String hint, {IconData? icon}) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 12, color: Colors.black38),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        prefixIcon: icon != null ? Icon(icon, size: 16) : null,
      );

  Widget _card(String titulo, IconData icono, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withAlpha(15), blurRadius: 6, offset: const Offset(0, 2))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _colorLugar.withAlpha(25),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              border: Border(
                  bottom: BorderSide(
                      color: _colorLugar.withAlpha(60), width: 1)),
            ),
            child: Row(children: [
              Icon(icono, size: 14, color: _colorLugar),
              const SizedBox(width: 6),
              Text(titulo,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _colorLugar)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children),
          ),
        ],
      ),
    );
  }

  Widget _galeriaFotos() {
    return SizedBox(
      height: 80,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          GestureDetector(
            onTap: _mostrarOpcionesFoto,
            child: Container(
              width: 80,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: Colors.grey.shade300, style: BorderStyle.solid),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_a_photo,
                      size: 22, color: _colorLugar),
                  const SizedBox(height: 4),
                  Text('${imagenes.length}/10',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.black45)),
                ],
              ),
            ),
          ),
          ...imagenes.asMap().entries.map((e) => Stack(
                children: [
                  Container(
                    width: 80,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      image: DecorationImage(
                        image: kIsWeb ? NetworkImage(e.value.path) as ImageProvider : FileImage(File(e.value.path)),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 3,
                    right: 9,
                    child: GestureDetector(
                      onTap: () =>
                          setState(() => imagenes.removeAt(e.key)),
                      child: const CircleAvatar(
                        radius: 10,
                        backgroundColor: Colors.black54,
                        child:
                            Icon(Icons.close, size: 12, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              )),
        ],
      ),
    );
  }

  // ─── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            // ── Header con grupo + clave
            Container(
              color: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Viaje',
                        isDense: true,
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                      ),
                      value: _grupoSeleccionado.isEmpty
                          ? null
                          : _grupoSeleccionado,
                      items: _gruposDropdown
                          .map((g) => DropdownMenuItem<String>(
                                value: g['IdGrupo'].toString(),
                                child: Text(g['NombreGrup'],
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() {
                        _grupoSeleccionado = v!;
                        // Otro viaje puede tener otro destino: los lugares
                        // elegidos ya no son válidos.
                        _lugarSeleccionado = null;
                        lugClavSelec = '';
                        _lugarEnviaSeleccionado = null;
                        _cargarResumen();
                      }),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Requerido' : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Chip de clave
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _colorLugar,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text('Clave',
                            style: TextStyle(
                                fontSize: 9,
                                color: Colors.white70)),
                        Text(_claveGenerada,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Mini resumen
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${resumen['cantidad']} paq',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.bold)),
                      Text('\$${((resumen['total'] as num).toDouble()).toStringAsFixed(0)}',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black45)),
                    ],
                  ),
                ],
              ),
            ),

            // ── Formulario
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Column(
                  children: [
                    // Card Destinatario
                    _card('Destinatario', Icons.person_pin_outlined, [
                      // Fila 1: Destino + Teléfono (igual espacio)
                      Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('DESTINO'),
                              DropdownButtonFormField<Lugar>(
                                decoration: _deco('Ciudad'),
                                value: _lugarSeleccionado,
                                items: lugares
                                    .where((l) =>
                                        l.statuslug && l.pais == _paisDestino)
                                    .map((l) => DropdownMenuItem<Lugar>(
                                          value: l,
                                          child: Text(l.nombre,
                                              style: const TextStyle(fontSize: 12)),
                                        ))
                                    .toList(),
                                onChanged: (v) => setState(() {
                                  _lugarSeleccionado = v;
                                  lugClavSelec = v!.idClav;
                                  _cargarResumen();
                                }),
                                validator: (v) => v == null ? 'Requerido' : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('TELÉFONO'),
                              TextFormField(
                                controller: _telefController,
                                decoration: InputDecoration(
                                  hintText: '10 dígitos',
                                  hintStyle: const TextStyle(
                                      fontSize: 12, color: Colors.black38),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 10),
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                  prefixIcon: const Icon(Icons.phone, size: 15),
                                ),
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0.5),
                                validator: (v) {
                                  if (v == null || v.isEmpty) return 'Requerido';
                                  if (v.length != 10) return '10 dígitos';
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                      ]),

                      // Fila 2: Nombre + botón buscar
                      _label('NOMBRE'),
                      Row(children: [
                        Expanded(
                          child: TextFormField(
                            controller: _nombreController,
                            decoration: _deco('Nombre completo',
                                icon: Icons.person_outline),
                            style: const TextStyle(fontSize: 13),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Requerido' : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Botón buscar cliente
                        Tooltip(
                          message: clienteEsValido ? 'Cliente encontrado' : 'Buscar cliente',
                          child: InkWell(
                            onTap: () async {
                              final c = await showDialog<Cliente?>(
                                context: context,
                                builder: (_) => const BuscarClienteDialog(),
                              );
                              if (!context.mounted) return;
                              setState(() {
                                if (c != null) {
                                  clienteid = c.ClienId;
                                  _nombreController.text = c.ClienNomb;
                                  _telefController.text = c.ClienTel;
                                  _direccController.text = c.ClienDir;
                                  clienteEsValido = true;
                                  lugClavSelec = c.ClienLug ?? '';
                                  // Solo si el lugar del cliente es un destino
                                  // válido para este viaje (si no, el
                                  // selector se rompería o quedaría mal).
                                  final coincide = lugares.where((l) =>
                                      l.statuslug &&
                                      l.idClav == c.ClienLug &&
                                      l.pais == _paisDestino);
                                  _lugarSeleccionado =
                                      coincide.isEmpty ? null : coincide.first;
                                  lugClavSelec =
                                      _lugarSeleccionado?.idClav ?? '';
                                } else {
                                  clienteid = '';
                                  clienteEsValido = false;
                                }
                                _cargarResumen();
                              });
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: clienteEsValido
                                    ? Colors.green.shade50
                                    : Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: clienteEsValido
                                      ? Colors.green
                                      : Colors.grey.shade300,
                                ),
                              ),
                              child: Icon(
                                clienteEsValido
                                    ? Icons.check_circle
                                    : Icons.search,
                                color: clienteEsValido
                                    ? Colors.green
                                    : Colors.grey,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ]),

                      // Fila 3: Dirección
                      _label('DIRECCIÓN'),
                      TextFormField(
                        controller: _direccController,
                        decoration: _deco('Dirección de entrega',
                            icon: Icons.location_on_outlined),
                        style: const TextStyle(fontSize: 13),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Requerida' : null,
                      ),
                    ]),

                    // Card Remitente
                    _card('Remitente', Icons.local_shipping_outlined, [
                      Row(children: [
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('ORIGEN'),
                              DropdownButtonFormField<String>(
                                value: _lugarEnviaSeleccionado,
                                decoration: _deco('Ciudad'),
                                items: lugares
                                    .where(
                                        (l) => l.statuslug && l.pais == _paisOrigen)
                                    .map((l) => DropdownMenuItem<String>(
                                          value: l.idClav,
                                          child: Text(l.nombre,
                                              style: const TextStyle(
                                                  fontSize: 12)),
                                        ))
                                    .toList(),
                                onChanged: (v) => setState(
                                    () => _lugarEnviaSeleccionado = v),
                                validator: (v) => (v == null || v.isEmpty)
                                    ? 'Requerido'
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _label('TELÉFONO'),
                              TextFormField(
                                controller: _telEnviaController,
                                decoration: _deco('10 dígitos',
                                    icon: Icons.phone),
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                style: const TextStyle(fontSize: 13),
                                validator: (v) {
                                  if (v == null || v.isEmpty) {
                                    return 'Requerido';
                                  }
                                  if (v.length != 10) return '10 dígitos';
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                      ]),
                      _label('NOMBRE'),
                      TextFormField(
                        controller: _nombreEnviaController,
                        decoration: _deco('Nombre de quien envía',
                            icon: Icons.person_outline),
                        style: const TextStyle(fontSize: 13),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Requerido' : null,
                      ),
                    ]),

                    // Card Notas + Fotos
                    _card('Notas y fotos', Icons.camera_alt_outlined, [
                      _label('OBSERVACIONES'),
                      TextFormField(
                        controller: _observacionesController,
                        decoration:
                            _deco('Instrucciones especiales, frágil, etc.'),
                        style: const TextStyle(fontSize: 13),
                        maxLines: 2,
                      ),
                      _label('FOTOS DEL PAQUETE'),
                      _galeriaFotos(),
                    ]),

                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),

            // ── Barra inferior
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withAlpha(20),
                      blurRadius: 8,
                      offset: const Offset(0, -2))
                ],
              ),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _resetear,
                    child: const Text('Limpiar'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _guardando ? null : _guardar,
                      icon: _guardando
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save),
                      label: Text(_guardando ? 'Guardando…' : 'Guardar paquete'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
