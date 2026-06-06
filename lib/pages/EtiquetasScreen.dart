import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:paqueteapp/services/pdf_service.dart';

class EtiquetasScreen extends StatefulWidget {
  const EtiquetasScreen({super.key});

  @override
  State<EtiquetasScreen> createState() => _EtiquetasScreenState();
}

class _EtiquetasScreenState extends State<EtiquetasScreen> {
  final _claveController = TextEditingController();
  final _cantidadController = TextEditingController(text: '54'); // 6x9
  String? _errorMsg;
  bool _esClavValida = false;

  @override
  void dispose() {
    _claveController.dispose();
    _cantidadController.dispose();
    super.dispose();
  }

  bool _validarClave(String clave) {
    // Formato: XX-## (2 letras, guion, 2 dígitos)
    final regex = RegExp(r'^[A-Z]{2}-\d{2}$');
    return regex.hasMatch(clave.toUpperCase());
  }

  void _onClaveChanged(String value) {
    final estaValida = _validarClave(value);
    setState(() {
      _esClavValida = estaValida;
      if (!estaValida && value.isNotEmpty) {
        _errorMsg = 'Formato: XX-## (ej: CH-24)';
      } else {
        _errorMsg = null;
      }
    });
  }

  Future<void> _generarEtiquetas() async {
    if (!_esClavValida) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clave inválida. Formato: XX-##')),
      );
      return;
    }

    try {
      final clave = _claveController.text.toUpperCase();

      final pdf = pw.Document();

      // Crear página landscape
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: pw.EdgeInsets.all(10),
          build: (pw.Context context) {
            return _construirMatrizEtiquetas(clave, 54);
          },
        ),
      );

      // Mostrar diálogo de cargando
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Generando PDF de etiquetas...')),
        );
      }

      // Generar nombre de archivo
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final nombreArchivo = 'etiquetas_${clave}_$timestamp';

      // Guardar y abrir con la app elegida por el usuario
      await PdfService.generarYAbrirPdf(
        pdf: pdf,
        nombreArchivo: nombreArchivo,
      );

      // Limpiar PDFs antiguos en background
      PdfService.limpiarPdfsAntiguos();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Etiquetas de $clave listas. Elige cómo compartirlas.'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  pw.Widget _construirMatrizEtiquetas(String clave, int cantidad) {
    const filas = 6;
    const columnas = 9;
    final totalEspacios = filas * columnas;

    List<pw.Widget> items = [];

    for (int i = 0; i < totalEspacios; i++) {
      items.add(
        pw.Container(
          width: double.infinity,
          height: double.infinity,
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 1),
          ),
          child: pw.Center(
            child: pw.Text(
              clave,
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ),
      );
    }

    return pw.GridView(
      crossAxisCount: columnas,
      childAspectRatio: 1.0,
      mainAxisSpacing: 0,
      crossAxisSpacing: 0,
      children: items,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: const Text('Generador de Etiquetas',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Instrucciones
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Formato de Clave',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '2 letras + guion + 2 dígitos',
                    style: TextStyle(fontSize: 12),
                  ),
                  Text(
                    'Ejemplo: CH-24, MX-01, US-42',
                    style: TextStyle(fontSize: 12, color: Colors.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Input de Clave
            Text(
              'Clave de Etiqueta',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _claveController,
              onChanged: _onClaveChanged,
              decoration: InputDecoration(
                hintText: 'CH-24',
                prefixIcon: const Icon(Icons.label),
                suffixIcon: _esClavValida
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : const Icon(Icons.cancel, color: Colors.red),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                errorText: _errorMsg,
              ),
              textCapitalization: TextCapitalization.characters,
            ),
            const SizedBox(height: 24),

            // Cantidad
            Text(
              'Cantidad de Etiquetas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cantidadController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: '54 (máximo: 54)',
                prefixIcon: const Icon(Icons.grid_3x3),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                helperText: 'Matriz: 6 filas × 9 columnas = 54 etiquetas',
              ),
            ),
            const SizedBox(height: 24),

            // Preview
            if (_esClavValida)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.green, width: 1.5),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Colors.green),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Clave válida: ${_claveController.text.toUpperCase()}',
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 32),

            // Botones
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _esClavValida ? _generarEtiquetas : null,
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Generar PDF'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Info adicional
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Características del PDF',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '✓ Formato acostado (landscape)',
                    style: TextStyle(fontSize: 11),
                  ),
                  Text(
                    '✓ Matriz 6×9 etiquetas',
                    style: TextStyle(fontSize: 11),
                  ),
                  Text(
                    '✓ Líneas de recorte',
                    style: TextStyle(fontSize: 11),
                  ),
                  Text(
                    '✓ Listo para imprimir',
                    style: TextStyle(fontSize: 11),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Puedes imprimir directamente o compartir por WhatsApp',
                    style: TextStyle(fontSize: 10, color: Colors.grey),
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
