import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/services/pdf_service.dart';
import 'package:http/http.dart' as http;

class DetallePaq extends StatelessWidget {
  final Paquete paquete;
  final String nombreLugar;

  const DetallePaq({
    super.key,
    required this.paquete,
    required this.nombreLugar,
  });

  // ─── HELPERS ──────────────────────────────────────────────────

  Color get _statusColor =>
      Color(Paquete.statusColor[paquete.statusP] ?? 0xFF90A4AE);
  String get _statusNom => Paquete.statusNom[paquete.statusP] ?? '?';

  List<Map<String, dynamic>> get _productos => (paquete.productos ?? [])
      .map<Map<String, dynamic>>(
        (p) => {
          'cantidad': (p['cantidad'] ?? 0) as int,
          'nombre': (p['nombre'] ?? '') as String,
          'precio': ((p['precio'] ?? 0) as num).toDouble(),
        },
      )
      .toList();

  List<String> get _fotos => (paquete.fotsPaq ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  double get _totalProductos => _productos.fold(
    0,
    (s, p) => s + (p['cantidad'] as int) * (p['precio'] as double),
  );

  // ─── PDF ──────────────────────────────────────────────────────

  Future<Uint8List> _generarPdf() async {
    final doc = pw.Document();
    final font = await PdfGoogleFonts.nunitoRegular();
    final fontBold = await PdfGoogleFonts.nunitoBold();

    // Descargar fotos para incluirlas en el PDF (máx 4)
    final List<pw.MemoryImage> pdfFotos = [];
    for (final url in _fotos.take(4)) {
      try {
        final res = await http.get(Uri.parse(url));
        if (res.statusCode == 200) {
          pdfFotos.add(pw.MemoryImage(res.bodyBytes));
        }
      } catch (_) {}
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // ── Encabezado empresa
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 10,
              ),
              decoration: pw.BoxDecoration(
                color: const PdfColor.fromInt(0xFF0094FC),
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'MEX EXPRES',
                    style: pw.TextStyle(
                      font: fontBold,
                      fontSize: 20,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Paquete: ${paquete.idPaq}',
                        style: pw.TextStyle(
                          font: fontBold,
                          fontSize: 14,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.Text(
                        nombreLugar,
                        style: pw.TextStyle(
                          font: font,
                          fontSize: 11,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.Text(
                        'Viaje: ${paquete.grupoId}',
                        style: pw.TextStyle(
                          font: font,
                          fontSize: 10,
                          color: PdfColors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // ── Dos columnas: Destinatario | Remitente
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: _seccionPdf(
                    titulo: 'DESTINATARIO',
                    icono: '',
                    filas: [
                      ['Nombre', paquete.clienteNom],
                      ['Teléfono', paquete.telCli],
                      ['Dirección', paquete.clienteDir],
                    ],
                    font: font,
                    fontBold: fontBold,
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  child: _seccionPdf(
                    titulo: 'REMITENTE',
                    icono: '',
                    filas: [
                      ['Nombre', paquete.nombreEnvia],
                      ['Teléfono', paquete.telEnvia],
                      ['Origen', paquete.clavIdEnvia ?? ''],
                    ],
                    font: font,
                    fontBold: fontBold,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 12),

            // ── Observaciones
            if (paquete.observa.isNotEmpty) ...[
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFFFF9C4),
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFFF9A825),
                    width: 0.5,
                  ),
                ),
                child: pw.Row(
                  children: [
                    pw.Text(
                      'NOTAS: ',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 10,
                        color: const PdfColor.fromInt(0xFFE65100),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        paquete.observa,
                        style: pw.TextStyle(font: font, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
            ],

            // ── Tabla productos
            if (_productos.isNotEmpty) ...[
              pw.Text(
                'CONTENIDO DEL PAQUETE',
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 11,
                  color: const PdfColor.fromInt(0xFF0094FC),
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Table(
                border: pw.TableBorder.all(
                  color: PdfColors.grey300,
                  width: 0.5,
                ),
                columnWidths: {
                  0: const pw.FixedColumnWidth(40),
                  1: const pw.FlexColumnWidth(),
                  2: const pw.FixedColumnWidth(60),
                  3: const pw.FixedColumnWidth(70),
                },
                children: [
                  // Header
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColor.fromInt(0xFFE3F2FD),
                    ),
                    children: [
                      _celdaPdf('Cant.', fontBold, center: true),
                      _celdaPdf('Artículo', fontBold),
                      _celdaPdf('Precio', fontBold, center: true),
                      _celdaPdf('Total', fontBold, center: true),
                    ],
                  ),
                  ..._productos.map((p) {
                    final total =
                        (p['cantidad'] as int) * (p['precio'] as double);
                    return pw.TableRow(
                      children: [
                        _celdaPdf('${p['cantidad']}', font, center: true),
                        _celdaPdf('${p['nombre']}', font),
                        _celdaPdf(
                          '\$${(p['precio'] as double).toStringAsFixed(2)}',
                          font,
                          center: true,
                        ),
                        _celdaPdf(
                          '\$${total.toStringAsFixed(2)}',
                          font,
                          center: true,
                        ),
                      ],
                    );
                  }),
                ],
              ),
              pw.SizedBox(height: 6),
              // Totales
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: pw.BoxDecoration(
                    color: const PdfColor.fromInt(0xFFE8F5E9),
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Artículos extra: \$${_totalProductos.toStringAsFixed(2)}',
                        style: pw.TextStyle(font: font, fontSize: 10),
                      ),
                      pw.Text(
                        'Traslado: \$${(paquete.total - _totalProductos).toStringAsFixed(2)}',
                        style: pw.TextStyle(font: font, fontSize: 10),
                      ),
                      pw.Divider(),
                      pw.Text(
                        'TOTAL: \$${paquete.total.toStringAsFixed(2)}',
                        style: pw.TextStyle(
                          font: fontBold,
                          fontSize: 13,
                          color: const PdfColor.fromInt(0xFF2E7D32),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(height: 12),
            ],

            // ── Fotos
            if (pdfFotos.isNotEmpty) ...[
              pw.Text(
                'FOTOS DEL PAQUETE',
                style: pw.TextStyle(
                  font: fontBold,
                  fontSize: 11,
                  color: const PdfColor.fromInt(0xFF0094FC),
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Wrap(
                spacing: 8,
                runSpacing: 8,
                children: pdfFotos
                    .map(
                      (img) => pw.Container(
                        width: 110,
                        height: 110,
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(
                            color: PdfColors.grey300,
                            width: 0.5,
                          ),
                          borderRadius: pw.BorderRadius.circular(4),
                          image: pw.DecorationImage(
                            image: img,
                            fit: pw.BoxFit.cover,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              pw.SizedBox(height: 12),
            ],

            // ── Footer
            pw.Spacer(),
            pw.Divider(color: PdfColors.grey300),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Generado: ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
                  style: pw.TextStyle(
                    font: font,
                    fontSize: 9,
                    color: PdfColors.grey,
                  ),
                ),
                pw.Text(
                  'Status: $_statusNom',
                  style: pw.TextStyle(font: fontBold, fontSize: 9),
                ),
                if (paquete.revisadoNom != null)
                  pw.Text(
                    'Aprobado por: ${paquete.revisadoNom}',
                    style: pw.TextStyle(
                      font: font,
                      fontSize: 9,
                      color: PdfColors.grey,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  pw.Widget _seccionPdf({
    required String titulo,
    String icono = '',
    required List<List<String>> filas,
    required pw.Font font,
    required pw.Font fontBold,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            titulo,
            style: pw.TextStyle(
              font: fontBold,
              fontSize: 10,
              color: const PdfColor.fromInt(0xFF0094FC),
            ),
          ),
          pw.Divider(color: PdfColors.grey300, height: 8),
          ...filas.map(
            (f) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(
                    width: 55,
                    child: pw.Text(
                      '${f[0]}:',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 9,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Text(
                      f[1].isEmpty ? '—' : f[1],
                      style: pw.TextStyle(font: font, fontSize: 9),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _celdaPdf(String texto, pw.Font font, {bool center = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(
        texto,
        textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
        style: pw.TextStyle(font: font, fontSize: 9),
      ),
    );
  }

  // ─── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final fotos = _fotos;
    final productos = _productos;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: Row(
          children: [
            Text(
              paquete.idPaq,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _statusColor.withAlpha(30),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _statusColor.withAlpha(100)),
              ),
              child: Text(
                _statusNom,
                style: TextStyle(
                  fontSize: 11,
                  color: _statusColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        actions: [
          // Botón imprimir / PDF
          FilledButton.icon(
            onPressed: () async {
              try {
                final pdfData = await _generarPdf();
                final timestamp = DateTime.now().millisecondsSinceEpoch;
                await PdfService.guardarYAbrirBytes(
                  bytes: pdfData,
                  nombreArchivo: 'paquete_${paquete.idPaq}_$timestamp',
                );
                PdfService.limpiarPdfsAntiguos();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Error al generar PDF: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.print, size: 16),
            label: const Text('Imprimir / PDF'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            // ── Info viaje
            _infoChip(),
            const SizedBox(height: 10),

            // ── Dos columnas: Destinatario + Remitente
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _cardInfo('Destinatario', Icons.person_pin_outlined, [
                    _datoFila('Nombre', paquete.clienteNom, bold: true),
                    _datoFila(
                      'Teléfono',
                      paquete.telCli,
                      icono: Icons.phone,
                      color: Colors.blue,
                      onTap: () {},
                    ),
                    _datoFila('Dirección', paquete.clienteDir),
                  ]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _cardInfo('Remitente', Icons.local_shipping_outlined, [
                    _datoFila('Nombre', paquete.nombreEnvia, bold: true),
                    _datoFila(
                      'Teléfono',
                      paquete.telEnvia,
                      icono: Icons.phone,
                      color: Colors.blue,
                    ),
                    _datoFila('Origen', paquete.clavIdEnvia ?? ''),
                  ]),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // ── Observaciones
            if (paquete.observa.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.sticky_note_2_outlined,
                      size: 16,
                      color: Colors.amber,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        paquete.observa,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),

            // ── Productos
            if (productos.isNotEmpty)
              _cardInfo('Contenido', Icons.inventory_2_outlined, [
                // Cabecera tabla
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  color: Colors.grey.shade100,
                  child: Row(
                    children: const [
                      SizedBox(
                        width: 36,
                        child: Text(
                          'Cant.',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.black45,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Artículo',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.black45,
                          ),
                        ),
                      ),
                      Text(
                        'Precio',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.black45,
                        ),
                      ),
                      SizedBox(width: 8),
                      SizedBox(
                        width: 60,
                        child: Text(
                          'Total',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.black45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ...productos.map((p) {
                  final total =
                      (p['cantidad'] as int) * (p['precio'] as double);
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: Colors.black12)),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${p['cantidad']}x',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${p['nombre']}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          '\$${(p['precio'] as double).toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 60,
                          child: Text(
                            '\$${total.toStringAsFixed(2)}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                // Totales
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(10),
                      bottomRight: Radius.circular(10),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Artículos extra \$${_totalProductos.toStringAsFixed(2)}  ·  '
                        'Traslado \$${(paquete.total - _totalProductos).toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                      Text(
                        'Total: \$${paquete.total.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2E7D32),
                        ),
                      ),
                    ],
                  ),
                ),
              ]),

            const SizedBox(height: 10),

            // ── Fotos
            if (fotos.isNotEmpty)
              _cardInfo('Fotos (${fotos.length})', Icons.camera_alt_outlined, [
                SizedBox(
                  height: 120,
                  child: PageView.builder(
                    itemCount: fotos.length,
                    controller: PageController(viewportFraction: 0.45),
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          fotos[i],
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: Colors.grey.shade200,
                            child: const Icon(
                              Icons.broken_image,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),

            // ── Revisión
            if (paquete.revisadoNom != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified, size: 16, color: Colors.green),
                    const SizedBox(width: 8),
                    Text(
                      'Aprobado por ${paquete.revisadoNom}',
                      style: const TextStyle(fontSize: 12, color: Colors.green),
                    ),
                    if (paquete.revisadoAt != null) ...[
                      const Spacer(),
                      Text(
                        '${paquete.revisadoAt!.day}/'
                        '${paquete.revisadoAt!.month}/'
                        '${paquete.revisadoAt!.year}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black38,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _infoChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.black12),
    ),
    child: Row(
      children: [
        const Icon(Icons.route, size: 14, color: Colors.black38),
        const SizedBox(width: 6),
        Text(
          paquete.grupoId,
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.location_on_outlined, size: 14, color: Colors.black38),
        const SizedBox(width: 4),
        Text(
          nombreLugar,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _cardInfo(String titulo, IconData icono, List<Widget> children) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(10),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icono, size: 13, color: Colors.black38),
                const SizedBox(width: 6),
                Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.black45,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ...children,
        ],
      ),
    );
  }

  Widget _datoFila(
    String label,
    String valor, {
    bool bold = false,
    IconData? icono,
    Color? color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 64,
              child: Text(
                label,
                style: const TextStyle(fontSize: 11, color: Colors.black38),
              ),
            ),
            if (icono != null)
              Icon(icono, size: 12, color: color ?? Colors.black54),
            if (icono != null) const SizedBox(width: 3),
            Expanded(
              child: Text(
                valor.isEmpty ? '—' : valor,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  color: color ?? Colors.black87,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
