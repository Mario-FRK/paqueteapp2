import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/providers/preferen_usr.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class CompletarPaq extends StatefulWidget {
  final Paquete paquete;

  const CompletarPaq({super.key, required this.paquete});

  @override
  State<CompletarPaq> createState() => _CompletarPaqState();
}

class _CompletarPaqState extends State<CompletarPaq> {
  late Paquete _paqueteEditando;
  List<Map<String, dynamic>> _productos = [];
  // Id estable por renglón: evita que los TextFormField reutilicen el texto
  // de otro renglón al insertar/borrar artículos (no se guarda en la BD).
  int _uidSeq = 0;
  List<String> imagenesExistentes = [];
  List<XFile> imagenesNuevas = [];
  final ImagePicker _picker = ImagePicker();

  double precioPorZona = 30.0;
  double peso = 0.0;

  bool _guardando = false;
  bool _bloqueado = false; // otro usuario está editando
  String _bloqueadoPorNom = '';
  bool _guardoCompleto = false; // true solo si guardó con "Sí, listo"
  String _firmaInicial = ''; // para detectar cambios sin guardar

  String _miUserId = '';
  String _miNombre = '';

  Timer? _heartbeatTimer;
  final _service = SupabaseService();

  // ─── INIT ──────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _paqueteEditando = widget.paquete.copyWith();
    peso = widget.paquete.peso;

    imagenesExistentes = widget.paquete.fotsPaq
            ?.split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        [];

    _productos = (widget.paquete.productos ?? []).map<Map<String, dynamic>>((p) {
      return {
        'uid': _uidSeq++,
        'cantidad': p['cantidad'] ?? 0,
        'nombre': p['nombre'] ?? '',
        'precio': (p['precio'] ?? 0).toDouble(),
      };
    }).toList();

    _firmaInicial = _firma();
    _iniciarBloqueo();
  }

  Future<void> _iniciarBloqueo() async {
    final prefs = await PreferencesUsr().getUser();
    _miUserId = prefs['id'] ?? '';
    _miNombre = prefs['name'] ?? 'Usuario';

    final ok = await _service.tomarBloqueo(
      idPaq: widget.paquete.idPaq,
      grupoId: widget.paquete.grupoId,
      userId: _miUserId,
      userNom: _miNombre,
    );

    if (!ok) {
      // Otro usuario lo está editando
      if (mounted) {
        setState(() {
          _bloqueado = true;
          _bloqueadoPorNom = widget.paquete.editandoNom ?? 'otro usuario';
        });
      }
      return;
    }

    // Auto-cambio a "Capturando" si está en Recogido
    if (widget.paquete.statusP == 1) {
      await _service.iniciarCaptura(widget.paquete.idPaq, widget.paquete.grupoId);
      if (mounted) {
        setState(() => _paqueteEditando =
            _paqueteEditando.copyWith(statusP: 2));
      }
    }

    // Heartbeat cada 2 minutos para renovar bloqueo
    _heartbeatTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      _service.renovarBloqueo(widget.paquete.idPaq, widget.paquete.grupoId);
    });
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    if (!_bloqueado) {
      _service.liberarBloqueo(widget.paquete.idPaq, widget.paquete.grupoId);
      // Si salió sin completar → regresar a Recogido (1)
      if (!_guardoCompleto) {
        _service.cambiarStatusPaquete(
            widget.paquete.idPaq, widget.paquete.grupoId, 1);
      }
    }
    super.dispose();
  }

  // ─── SALIR ─────────────────────────────────────────────────────

  /// Resumen de todo lo editable; si cambia respecto al inicial hay cambios.
  String _firma() => [
        _productos
            .map((p) => '${p['cantidad']}|${p['nombre']}|${p['precio']}')
            .join(';'),
        peso,
        imagenesNuevas.length,
        imagenesExistentes.length,
        _paqueteEditando.clienteNom,
        _paqueteEditando.telCli,
        _paqueteEditando.clienteDir,
        _paqueteEditando.nombreEnvia,
        _paqueteEditando.telEnvia,
        _paqueteEditando.observa,
      ].join('§');

  bool get _hayCambios => _firma() != _firmaInicial;

  Future<void> _alIntentarSalir(bool didPop) async {
    if (didPop) return;
    // Sin cambios, bloqueado por otro usuario o ya guardado: salir directo.
    if (_bloqueado || _guardoCompleto || _guardando || !_hayCambios) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final accion = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Salir sin guardar?'),
        content: const Text(
            'Hay cambios sin guardar (artículos, peso, fotos o datos). '
            'Si sales ahora se pierden y el paquete vuelve a Recogido.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'seguir'),
            child: const Text('Seguir editando'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'salir'),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Salir sin guardar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'guardar'),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accion == 'salir') {
      Navigator.pop(context);
    } else if (accion == 'guardar') {
      _guardar();
    }
  }

  // ─── GUARDAR ───────────────────────────────────────────────────

  double get _totalExtra => _productos.fold(0.0, (sum, item) {
        final c = (item['cantidad'] ?? 0) as num;
        final p = (item['precio'] ?? 0.0) as num;
        return sum + (c * p);
      });

  /// Libras que se cobran: hasta 10 lb se cobra el mínimo (10 lb); arriba de
  /// 10 se redondea a libras enteras. Sin peso capturado (0) no hay flete.
  double get _librasCobradas {
    if (peso <= 0) return 0;
    if (peso <= 10) return 10;
    return peso.roundToDouble();
  }

  double get _flete => _librasCobradas * precioPorZona;

  double get _totalFinal => _totalExtra + _flete;

  Future<void> _guardar() async {
    if (_bloqueado) return;

    // Preguntar si el paquete está completo
    final completo = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Guardar paquete'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('¿El paquete está completo?\n(artículos y fotos listos)'),
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.info_outline, size: 16, color: Colors.black45),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Sí → queda como Pendiente de revisión\n'
                'No → se guarda como Capturando',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          ]),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null), // cancelar, no salir
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false), // guarda y sale, vuelve a Recogido
            child: const Text('Guardar y salir'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true), // completo → Pendiente
            child: const Text('Sí, listo ✓'),
          ),
        ],
      ),
    );

    if (completo == null) return; // Cancelar → seguir editando
    if (!mounted) return;
    setState(() => _guardando = true);

    try {
      String? fotsCadena = imagenesExistentes.join(',');
      if (imagenesNuevas.isNotEmpty) {
        try {
          final paqId = '${widget.paquete.grupoId}${widget.paquete.idPaq}';
          final nuevasUrls =
              await _service.subirImagenesYObtenerCadena(paqId, imagenesNuevas);
          if (nuevasUrls.isNotEmpty) {
            fotsCadena =
                fotsCadena.isEmpty ? nuevasUrls : '$fotsCadena,$nuevasUrls';
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Error al subir fotos: $e'),
              backgroundColor: Colors.red,
            ));
          }
          return;
        }
      }

      // Si está completo → status 3 (Pendiente), sino mantiene 2 (Capturando)
      final nuevoStatus = completo ? 3 : 2;

      final ok = await _service.actualizarPaquete(
        idPaq: widget.paquete.idPaq,
        grupoId: widget.paquete.grupoId,
        clienteNom: _paqueteEditando.clienteNom,
        telCli: _paqueteEditando.telCli,
        clienteDir: _paqueteEditando.clienteDir,
        nombreEnvia: _paqueteEditando.nombreEnvia,
        telEnvia: _paqueteEditando.telEnvia,
        productos: _productos
            .map((p) => {
                  'cantidad': p['cantidad'],
                  'nombre': p['nombre'],
                  'precio': p['precio'],
                })
            .toList(),
        observa: _paqueteEditando.observa,
        peso: peso,
        total: _totalFinal,
        fotsPaq: fotsCadena.isEmpty ? null : fotsCadena,
        statusP: nuevoStatus,
      );

      // Marcar flag para que dispose no revierta el status
      if (completo) {
        _guardoCompleto = true;
        _heartbeatTimer?.cancel();
        await _service.liberarBloqueo(
            widget.paquete.idPaq, widget.paquete.grupoId);
      }

      if (mounted) {
        if (ok) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(completo
                ? '✓ Paquete marcado como Pendiente de revisión'
                : '✓ Guardado — continúa capturando'),
            backgroundColor: Colors.green,
          ));
          Navigator.pop(context, true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Error al guardar, intenta de nuevo'),
            backgroundColor: Colors.red,
          ));
        }
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ─── FOTOS ─────────────────────────────────────────────────────

  void _mostrarOpcionesFoto() {
    if ((imagenesNuevas.length + imagenesExistentes.length) >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Máximo 10 fotos permitidas')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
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
    if ((imagenesNuevas.length + imagenesExistentes.length) >= 10) return;
    final XFile? imagen = await _picker.pickImage(source: source);
    if (imagen != null) setState(() => imagenesNuevas.add(imagen));
  }

  void _eliminarFoto(int index, bool esDeBase) {
    setState(() {
      if (esDeBase) {
        imagenesExistentes.removeAt(index);
      } else {
        imagenesNuevas.removeAt(index);
      }
    });
  }

  // ─── WIDGETS ───────────────────────────────────────────────────

  Widget _galeriaFotos() {
    final todasLasFotos = [
      ...imagenesNuevas.map((e) => {'tipo': 'nueva', 'objeto': e}),
      ...imagenesExistentes.map((e) => {'tipo': 'base', 'objeto': e}),
    ];

    return SizedBox(
      height: 100,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: todasLasFotos.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return GestureDetector(
              onTap: _bloqueado ? null : _mostrarOpcionesFoto,
              child: Container(
                width: 100,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
                child: const Center(
                  child: Icon(Icons.add_a_photo, size: 30, color: Colors.black54),
                ),
              ),
            );
          }

          final foto = todasLasFotos[index - 1];
          final esNueva = foto['tipo'] == 'nueva';

          return Stack(
            children: [
              Container(
                width: 100,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  image: DecorationImage(
                    image: esNueva
                        ? (kIsWeb ? NetworkImage((foto['objeto'] as XFile).path) as ImageProvider : FileImage(File((foto['objeto'] as XFile).path)))
                        : NetworkImage(foto['objeto'] as String)
                            as ImageProvider,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              if (!_bloqueado)
                Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () => _eliminarFoto(index - 1, !esNueva),
                    child: const CircleAvatar(
                      radius: 12,
                      backgroundColor: Colors.black54,
                      child: Icon(Icons.close, size: 14, color: Colors.white),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _tablaProductos() {
    // Recalcular totales por fila
    for (var item in _productos) {
      final c = (item['cantidad'] ?? 0) as num;
      final p = (item['precio'] ?? 0.0) as num;
      item['total'] = (c * p).toDouble();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Productos', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(
          children: [
            _campoMini('Extra', _totalExtra.toStringAsFixed(2), readOnly: true),
            const SizedBox(width: 6),
            _campoMini(
              'Peso (lb)',
              peso.toString(),
              readOnly: _bloqueado,
              onChanged: (val) =>
                  setState(() => peso = double.tryParse(val) ?? 0),
            ),
            const SizedBox(width: 6),
            _campoMini(
                'Traslado', _flete.toStringAsFixed(2),
                readOnly: true),
            const SizedBox(width: 6),
            _campoMini('Total', _totalFinal.toStringAsFixed(2),
                readOnly: true),
          ],
        ),
        const SizedBox(height: 6),
        if (!_bloqueado)
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  _productos.insert(0, {
                    'cantidad': 0,
                    'nombre': '',
                    'precio': 0.0,
                    'total': 0.0,
                  });
                });
              },
              icon: const Icon(Icons.add, size: 16),
              label:
                  const Text('Agregar producto', style: TextStyle(fontSize: 12)),
              style: ElevatedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Column(
          children: _productos.asMap().entries.map((entry) {
            final index = entry.key;
            final producto = entry.value;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: TextFormField(
                      initialValue: producto['cantidad']?.toString() ?? '0',
                      keyboardType: TextInputType.number,
                      readOnly: _bloqueado,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Cant.',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) => setState(() {
                        _productos[index]['cantidad'] =
                            int.tryParse(val) ?? 0;
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      initialValue: producto['nombre'] ?? '',
                      readOnly: _bloqueado,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Artículo',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) => setState(
                          () => _productos[index]['nombre'] = val),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      initialValue:
                          producto['precio']?.toString() ?? '0',
                      keyboardType: TextInputType.number,
                      readOnly: _bloqueado,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Precio',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) => setState(() {
                        _productos[index]['precio'] =
                            double.tryParse(val) ?? 0.0;
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      key: ValueKey('total_$index\_${producto['total']}'),
                      initialValue:
                          (producto['total'] as double?)
                                  ?.toStringAsFixed(2) ??
                              '0.00',
                      readOnly: true,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Total',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  if (!_bloqueado)
                    IconButton(
                      icon: const Icon(Icons.delete,
                          size: 18, color: Colors.red),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () =>
                          setState(() => _productos.removeAt(index)),
                    ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _campoMini(String label, String valor,
      {bool readOnly = false, Function(String)? onChanged}) {
    return Expanded(
      child: TextFormField(
        key: ValueKey('$label\_$valor'),
        initialValue: valor,
        readOnly: readOnly,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: 12),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          border: const OutlineInputBorder(),
        ),
        onChanged: onChanged,
      ),
    );
  }

  void _editarCampo(
    String titulo,
    String valorActual,
    Function(String) onSave, [
    TextInputType tipo = TextInputType.text,
    List<TextInputFormatter>? formatters,
  ]) {
    if (_bloqueado) return;
    final controller = TextEditingController(text: valorActual);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Editar $titulo'),
        content: TextField(
          controller: controller,
          keyboardType: tipo,
          inputFormatters: formatters,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () {
              onSave(controller.text.trim());
              Navigator.pop(context);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Widget _campoEditable({
    required String titulo,
    required String valor,
    required Function(String) onSave,
    TextInputType tipo = TextInputType.text,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return InkWell(
      onTap: _bloqueado
          ? null
          : () => _editarCampo(titulo, valor, onSave, tipo, inputFormatters),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Row(
          children: [
            Expanded(
              flex: 1,
              child: Align(
                alignment: Alignment.centerRight,
                child: Text('$titulo:',
                    style:
                        const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 3, child: Text(valor)),
            if (!_bloqueado)
              const Icon(Icons.edit, size: 16, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  // ─── HELPERS UI ───────────────────────────────────────────────

  static const Map<int, String> _statusNom = {
    1: 'Recogido', 2: 'Capturando', 3: 'Empaquetado',
    4: 'Entregado', 5: 'Cancelado',
  };
  static const Map<int, Color> _statusColor = {
    1: Color(0xFF90A4AE), 2: Color(0xFFFFB300), 3: Color(0xFF42A5F5),
    4: Color(0xFF66BB6A), 5: Color(0xFFEF5350),
  };

  Widget _seccionCard(String titulo, IconData icono, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: Colors.black.withAlpha(12),
              blurRadius: 6, offset: const Offset(0, 2))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            Icon(icono, size: 14, color: Colors.black45),
            const SizedBox(width: 6),
            Text(titulo,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black54,
                    letterSpacing: 0.5)),
          ]),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      ]),
    );
  }

  Widget _fila(String label, String valor, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          SizedBox(
            width: 80,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 11,
                    color: Colors.black45,
                    fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(valor.isEmpty ? '—' : valor,
                style: const TextStyle(fontSize: 13)),
          ),
          if (onTap != null)
            const Icon(Icons.edit, size: 14, color: Colors.black26),
        ]),
      ),
    );
  }

  // ─── BUILD ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Confirmación al salir con cambios sin guardar (botón atrás o flecha).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _alIntentarSalir(didPop),
      child: _pantalla(context),
    );
  }

  Widget _pantalla(BuildContext context) {
    final status = _paqueteEditando.statusP;
    final sColor = _statusColor[status] ?? Colors.grey;
    final sNom = _statusNom[status] ?? '?';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: Row(children: [
          Text(widget.paquete.idPaq,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: sColor.withAlpha(30),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: sColor.withAlpha(100)),
            ),
            child: Text(sNom,
                style: TextStyle(
                    fontSize: 11, color: sColor, fontWeight: FontWeight.bold)),
          ),
        ]),
        actions: [
          if (!_bloqueado)
            _guardando
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : TextButton.icon(
                    onPressed: _guardar,
                    icon: const Icon(Icons.save, size: 18),
                    label: const Text('Guardar'),
                    style: TextButton.styleFrom(foregroundColor: Colors.green),
                  ),
        ],
      ),
      body: _bloqueado
          ? _pantallaBloqueo()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                // ── Info del viaje
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Row(children: [
                    const Icon(Icons.local_shipping_outlined,
                        size: 16, color: Colors.black38),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(widget.paquete.grupoId,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                    ),
                    Text(widget.paquete.lugarId,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                  ]),
                ),

                // ── Destinatario
                _seccionCard('DESTINATARIO', Icons.person_pin_outlined, [
                  _fila('Nombre', _paqueteEditando.clienteNom,
                      _bloqueado ? null : () => _editarCampo('Cliente',
                          _paqueteEditando.clienteNom,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(clienteNom: v)))),
                  const Divider(height: 1),
                  _fila('Teléfono', _paqueteEditando.telCli,
                      _bloqueado ? null : () => _editarCampo('Teléfono',
                          _paqueteEditando.telCli,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(telCli: v)),
                          TextInputType.phone,
                          [LengthLimitingTextInputFormatter(10)])),
                  const Divider(height: 1),
                  _fila('Dirección', _paqueteEditando.clienteDir,
                      _bloqueado ? null : () => _editarCampo('Dirección',
                          _paqueteEditando.clienteDir,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(clienteDir: v)))),
                ]),

                // ── Remitente
                _seccionCard('REMITENTE', Icons.store_outlined, [
                  _fila('Nombre', _paqueteEditando.nombreEnvia,
                      _bloqueado ? null : () => _editarCampo('Nombre envía',
                          _paqueteEditando.nombreEnvia,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(nombreEnvia: v)))),
                  const Divider(height: 1),
                  _fila('Teléfono', _paqueteEditando.telEnvia,
                      _bloqueado ? null : () => _editarCampo('Tel. envía',
                          _paqueteEditando.telEnvia,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(telEnvia: v)),
                          TextInputType.phone,
                          [LengthLimitingTextInputFormatter(10)])),
                  const Divider(height: 1),
                  _fila('Notas', _paqueteEditando.observa,
                      _bloqueado ? null : () => _editarCampo('Observaciones',
                          _paqueteEditando.observa,
                          (v) => setState(() => _paqueteEditando =
                              _paqueteEditando.copyWith(observa: v)))),
                ]),

                // ── Fotos
                _seccionCard('FOTOS', Icons.camera_alt_outlined, [
                  _galeriaFotos(),
                ]),

                // ── Productos
                _seccionCard('CONTENIDO', Icons.inventory_2_outlined, [
                  // Totales
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F7FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _miniTotal('Artículos extra',
                              '\$${_totalExtra.toStringAsFixed(2)}',
                              Colors.blueAccent),
                          _miniTotal('Peso',
                              '${peso.toStringAsFixed(1)} lb', Colors.purple),
                          _miniTotal('Traslado',
                              '\$${_flete.toStringAsFixed(2)}',
                              Colors.teal),
                          _miniTotal('Total',
                              '\$${_totalFinal.toStringAsFixed(2)}',
                              Colors.green, bold: true),
                        ]),
                  ),
                  // Campo peso
                  Row(children: [
                    const Text('Peso (lb):',
                        style: TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 80,
                      child: TextFormField(
                        key: ValueKey('peso_$peso'),
                        initialValue: peso.toString(),
                        readOnly: _bloqueado,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 8, vertical: 8),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) =>
                            setState(() => peso = double.tryParse(v) ?? 0),
                      ),
                    ),
                    if (!_bloqueado) ...[
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => setState(() => _productos.insert(0, {
                              'uid': _uidSeq++,
                              'cantidad': 1,
                              'nombre': '',
                              'precio': 0.0,
                              'total': 0.0,
                            })),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Agregar',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 8),
                  // Tabla
                  if (_productos.isNotEmpty)
                    Container(
                      decoration: BoxDecoration(
                          border: Border.all(color: Colors.black12),
                          borderRadius: BorderRadius.circular(8)),
                      child: Column(
                        children: _productos.asMap().entries.map((entry) {
                          final i = entry.key;
                          final p = entry.value;
                          final c = (p['cantidad'] ?? 0) as num;
                          final pr = (p['precio'] ?? 0.0) as num;
                          p['total'] = (c * pr).toDouble();
                          return Container(
                            key: ValueKey(p['uid']),
                            decoration: BoxDecoration(
                              border: i > 0
                                  ? const Border(
                                      top: BorderSide(color: Colors.black12))
                                  : null,
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Row(children: [
                              SizedBox(
                                width: 44,
                                child: TextFormField(
                                  initialValue:
                                      p['cantidad']?.toString() ?? '1',
                                  keyboardType: TextInputType.number,
                                  readOnly: _bloqueado,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                      hintText: 'Cant',
                                      isDense: true,
                                      border: InputBorder.none),
                                  onChanged: (v) => setState(() =>
                                      _productos[i]['cantidad'] =
                                          int.tryParse(v) ?? 0),
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  initialValue: p['nombre'] ?? '',
                                  readOnly: _bloqueado,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                      hintText: 'Artículo',
                                      isDense: true,
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.symmetric(
                                          horizontal: 6)),
                                  onChanged: (v) => setState(
                                      () => _productos[i]['nombre'] = v),
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              SizedBox(
                                width: 60,
                                child: TextFormField(
                                  initialValue:
                                      p['precio']?.toString() ?? '0',
                                  keyboardType: TextInputType.number,
                                  readOnly: _bloqueado,
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 12),
                                  decoration: const InputDecoration(
                                      hintText: 'Precio',
                                      isDense: true,
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.symmetric(
                                          horizontal: 6)),
                                  onChanged: (v) => setState(() =>
                                      _productos[i]['precio'] =
                                          double.tryParse(v) ?? 0.0),
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              SizedBox(
                                width: 60,
                                child: Text(
                                  '\$${(p['total'] as double).toStringAsFixed(0)}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (!_bloqueado) ...[
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () => setState(
                                      () => _productos.removeAt(i)),
                                  child: const Icon(Icons.delete_outline,
                                      size: 16, color: Colors.red),
                                ),
                              ],
                            ]),
                          );
                        }).toList(),
                      ),
                    ),
                ]),

                const SizedBox(height: 80),
              ]),
            ),
    );
  }

  Widget _miniTotal(String label, String valor, Color color,
      {bool bold = false}) {
    return Column(children: [
      Text(valor,
          style: TextStyle(
              fontSize: bold ? 14 : 13,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              color: color)),
      Text(label,
          style: const TextStyle(fontSize: 10, color: Colors.black45)),
    ]);
  }

  Widget _pantallaBloqueo() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock, size: 64, color: Colors.orange),
            const SizedBox(height: 16),
            const Text(
              'Paquete en edición',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '$_bloqueadoPorNom está editando este paquete en este momento.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 8),
            const Text(
              'El bloqueo se libera automáticamente si no hay actividad en 5 minutos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back),
              label: const Text('Regresar'),
            ),
          ],
        ),
      ),
    );
  }
}
