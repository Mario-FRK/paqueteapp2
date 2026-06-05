import 'dart:async';
import 'package:flutter/material.dart';
import 'package:paqueteapp/models/ClientesModel.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class BuscarClienteDialog extends StatefulWidget {
  const BuscarClienteDialog({super.key});

  @override
  State<BuscarClienteDialog> createState() => _BuscarClienteDialogState();
}

class _BuscarClienteDialogState extends State<BuscarClienteDialog> {
  final TextEditingController _nombreCtrl = TextEditingController();
  final TextEditingController _telefonoCtrl = TextEditingController();
  Timer? _debounce;
  List<Cliente> _resultados = [];
  Cliente? _clienteSeleccionado;

  @override
  void initState() {
    super.initState();
    _nombreCtrl.addListener(_onBuscarChanged);
    _telefonoCtrl.addListener(_onBuscarChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nombreCtrl.dispose();
    _telefonoCtrl.dispose();
    super.dispose();
  }

  void _onBuscarChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _buscarClientes();
    });
  }

  Future<void> _buscarClientes() async {
    final nombre = _nombreCtrl.text.trim();
    final telefono = _telefonoCtrl.text.trim();

    // Si ambos están vacíos, limpiamos los resultados
    if (nombre.isEmpty && telefono.isEmpty) {
      setState(() {
        _resultados = [];
        _clienteSeleccionado = null;
      });
      return;
    }

    final data = await SupabaseService()
        .buscarClientes(nombre: nombre, telefono: telefono);

    // Verifica si hay resultados
    final resultadosFiltrados = data.map((e) => Cliente.fromMap(e)).toList();

    setState(() {
      _resultados = resultadosFiltrados;
      // Si el cliente seleccionado ya no está en la nueva lista, lo quitamos
      if (!_resultados.contains(_clienteSeleccionado)) {
        _clienteSeleccionado = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      title: const Text('Buscar Cliente'),
      content: SizedBox(
        height: screenHeight * 0.75,
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fila con ambos campos
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nombreCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _telefonoCtrl,
                    decoration: const InputDecoration(labelText: 'Teléfono'),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),
            Expanded(
              child: _resultados.isEmpty
                  ? const Center(child: Text('No hay resultados.'))
                  : ListView.builder(
                      itemCount: _resultados.length,
                      itemBuilder: (context, index) {
                        final cliente = _resultados[index];
                        return ListTile(
                          dense: true, // Compacto
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          title: Text(cliente.ClienNomb,
                              style: const TextStyle(fontSize: 14)),
                          subtitle: Text(
                            '${cliente.ClienTel} • ${cliente.ClienDir}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: cliente == _clienteSeleccionado,
                          selectedTileColor: Colors.green[100],
                          onTap: () {
                            setState(() {
                              _clienteSeleccionado = cliente;
                            });
                          },
                        );
                      },
                    ),
            ),
            if (_clienteSeleccionado != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Seleccionado: ${_clienteSeleccionado!.ClienNomb}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(context, null); // retorna null
          },
          child: const Text('Cerrar'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(context, _clienteSeleccionado); // retorna el cliente
          },
          child: const Text('Aceptar'),
        ),
      ],
    );
  }
}
