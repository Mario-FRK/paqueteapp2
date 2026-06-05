import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class LugaresScreen extends StatefulWidget {
  @override
  _LugaresScreenState createState() => _LugaresScreenState();
}

class _LugaresScreenState extends State<LugaresScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _claveController = TextEditingController();
  final TextEditingController _nombreController = TextEditingController();
  final TextEditingController _cpController = TextEditingController();
  final TextEditingController _costoController = TextEditingController();

  Color _colorSeleccionado = Colors.blue;
  String _paisSeleccionado = 'US';

  List<Lugar> lugaresActivos = [];
  List<Lugar> lugaresInactivos = [];

  void cargarLugares() async {
    final lugares = await SupabaseService().obtenerLugares();

    setState(() {
      lugaresActivos = lugares.where((lugar) => lugar.statuslug).toList();
      lugaresInactivos = lugares.where((lugar) => !lugar.statuslug).toList();
    });
  }

  void _guardarLugar() async {
    if (_formKey.currentState!.validate()) {
      final nuevoLugar = Lugar(
        idClav: _claveController.text.trim(),
        nombre: _nombreController.text.trim(),
        pais: _paisSeleccionado, // o campo real de país si lo cambiaste
        precio: double.tryParse(_costoController.text.trim()) ?? 0.0,
        color: _colorSeleccionado.value.toRadixString(16),
        statuslug: true,
      );

      await SupabaseService().insertarLugar(nuevoLugar);

      _claveController.clear();
      _nombreController.clear();
      _cpController.clear();
      _costoController.clear();
      _colorSeleccionado = Colors.blue;

      cargarLugares(); // Refresca la lista desde Supabase
    }
  }

  Future<void> _elegirColor() async {
    Color? nuevoColor = await showDialog<Color>(
      context: context,
      builder: (context) {
        Color tempColor = _colorSeleccionado;
        return AlertDialog(
          title: const Text('Seleccionar color'),
          content: SingleChildScrollView(
            child: BlockPicker(
              pickerColor: _colorSeleccionado,
              onColorChanged: (color) => tempColor = color,
            ),
          ),
          actions: [
            TextButton(
              child: const Text('Cancelar'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            ElevatedButton(
              child: const Text('Seleccionar'),
              onPressed: () => Navigator.of(context).pop(tempColor),
            ),
          ],
        );
      },
    );

    if (nuevoColor != null) {
      setState(() => _colorSeleccionado = nuevoColor);
    }
  }

  @override
  void initState() {
    super.initState();
    cargarLugares();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Administrar Lugares")),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Card(
                color: const Color(0xFFE3F2FD),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text("Nuevo Lugar",
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _claveController,
                                decoration: const InputDecoration(
                                  labelText: 'Clave',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                validator: (value) =>
                                    value!.isEmpty ? 'Campo obligatorio' : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _nombreController,
                                decoration: const InputDecoration(
                                  labelText: 'Nombre',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                validator: (value) =>
                                    value!.isEmpty ? 'Campo obligatorio' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                decoration: const InputDecoration(
                                  labelText: 'Pais',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                value:
                                    _paisSeleccionado, // <--- este valor lo guarda
                                items: ['US', 'MX']
                                    .map((value) => DropdownMenuItem(
                                        value: value,
                                        child: Text(value,
                                            style:
                                                const TextStyle(fontSize: 12))))
                                    .toList(),
                                onChanged: (valor) {
                                  setState(() {
                                    _paisSeleccionado = valor!;
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: _costoController,
                                decoration: const InputDecoration(
                                  labelText: 'Costo',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                validator: (value) =>
                                    value!.isEmpty ? 'Campo obligatorio' : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                                flex: 2,
                                child: Row(
                                  children: [
                                    const Text("Color:",
                                        style: TextStyle(fontSize: 13)),
                                    const SizedBox(width: 10),
                                    GestureDetector(
                                      onTap: _elegirColor,
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: _colorSeleccionado,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border:
                                              Border.all(color: Colors.black26),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '#${_colorSeleccionado.value.toRadixString(16).padLeft(8, '0').toUpperCase()}',
                                      style: const TextStyle(fontSize: 8),
                                    ),
                                  ],
                                ))
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed: _guardarLugar,
                            icon: const Icon(Icons.save, size: 18),
                            label: const Text("Guardar",
                                style: TextStyle(fontSize: 13)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Divider(),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text("Lugares Registrados",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Lugares Activos",
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: lugaresActivos.length,
                    itemBuilder: (context, index) {
                      final lugar = lugaresActivos[index];
                      final colorLugar = Color(
                        int.tryParse(lugar.color, radix: 16) ??
                            Colors.grey.value,
                      );

                      return Dismissible(
                        key: Key(lugar.idClav),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: Colors.red,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: const Icon(Icons.delete, color: Colors.white),
                        ),
                        onDismissed: (direction) async {
                          await SupabaseService()
                              .cambiarStatusLugar(lugar.idClav, false);
                          cargarLugares(); // recarga después de cambiar
                        },
                        child: Card(
                          color: colorLugar.withOpacity(0.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 3,
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          child: ListTile(
                            title: Text(
                              lugar.nombre,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Clave: ${lugar.idClav}"),
                                Text(
                                    "País: ${lugar.pais} - Costo: \$${lugar.precio.toStringAsFixed(2)}"),
                              ],
                            ),
                            isThreeLine: true,
                            onLongPress: () {
                              final TextEditingController _precioController =
                                  TextEditingController(
                                text: lugar.precio.toString(),
                              );

                              showDialog(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title:
                                      Text('Editar Precio de ${lugar.nombre}'),
                                  content: TextFormField(
                                    controller: _precioController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: 'Nuevo Precio',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('Cancelar'),
                                    ),
                                    ElevatedButton(
                                      onPressed: () async {
                                        final nuevoPrecio = double.tryParse(
                                            _precioController.text.trim());
                                        if (nuevoPrecio != null) {
                                          final nuevoLugar = lugar.copyWith(
                                              precio: nuevoPrecio);
                                          await SupabaseService()
                                              .actualizarLugar(nuevoLugar);
                                          Navigator.pop(context);
                                          cargarLugares(); // Refrescar después de actualizar
                                        }
                                      },
                                      child: const Text('Guardar'),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  const Text("Lugares en Baja",
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: lugaresInactivos.length,
                    itemBuilder: (context, index) {
                      final lugar = lugaresInactivos[index];
                      final colorLugar = Color(
                        int.tryParse(lugar.color, radix: 16) ??
                            Colors.grey.value,
                      );

                      return Dismissible(
                        key: Key(lugar.idClav),
                        direction: DismissDirection.startToEnd,
                        background: Container(
                          color: Colors.green,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: const Icon(Icons.check_circle,
                              color: Colors.white),
                        ),
                        onDismissed: (direction) async {
                          await SupabaseService()
                              .cambiarStatusLugar(lugar.idClav, true);
                          cargarLugares(); // recarga después de cambiar
                        },
                        child: Card(
                          color: colorLugar.withOpacity(0.3),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 2,
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          child: ListTile(
                            title: Text(
                              lugar.nombre,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Clave: ${lugar.idClav}"),
                                Text(
                                    "País: ${lugar.pais} - Costo: \$${lugar.precio.toStringAsFixed(2)}"),
                              ],
                            ),
                            isThreeLine: true,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }
}
