import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:printing/printing.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/widgets.dart' as pw;

class PdfService {
  // Obtiene la carpeta temporal para guardar PDFs
  static Future<Directory> _getTemporaryDirectory() async {
    return await getTemporaryDirectory();
  }

  // Genera, guarda y abre un PDF desde pw.Document
  static Future<void> generarYAbrirPdf({
    required pw.Document pdf,
    required String nombreArchivo, // ej: "reportes_completo"
  }) async {
    if (kIsWeb) {
      // En navegador no hay sistema de archivos: se descarga el PDF.
      await Printing.sharePdf(
          bytes: await pdf.save(), filename: '$nombreArchivo.pdf');
      return;
    }
    try {
      final tempDir = await _getTemporaryDirectory();
      final pdfPath = '${tempDir.path}/$nombreArchivo.pdf';

      // Guardar el archivo
      final file = File(pdfPath);
      await file.writeAsBytes(await pdf.save());

      print('PDF guardado en: $pdfPath');

      // Abrir con la aplicación elegida por el usuario
      final result = await OpenFile.open(pdfPath);

      if (result.type == ResultType.noAppToOpen) {
        print('No hay aplicación para abrir PDF');
      } else if (result.type == ResultType.fileNotFound) {
        print('Archivo no encontrado');
      }
    } catch (e) {
      print('Error generando PDF: $e');
      rethrow;
    }
  }

  // Guarda y abre un PDF desde bytes (para PDFs ya generados)
  static Future<void> guardarYAbrirBytes({
    required List<int> bytes,
    required String nombreArchivo,
  }) async {
    if (kIsWeb) {
      await Printing.sharePdf(
          bytes: Uint8List.fromList(bytes), filename: '$nombreArchivo.pdf');
      return;
    }
    try {
      final tempDir = await _getTemporaryDirectory();
      final pdfPath = '${tempDir.path}/$nombreArchivo.pdf';

      // Guardar el archivo
      final file = File(pdfPath);
      await file.writeAsBytes(bytes);

      print('PDF guardado en: $pdfPath');

      // Abrir con la aplicación elegida por el usuario
      final result = await OpenFile.open(pdfPath);

      if (result.type == ResultType.noAppToOpen) {
        print('No hay aplicación para abrir PDF');
      } else if (result.type == ResultType.fileNotFound) {
        print('Archivo no encontrado');
      }
    } catch (e) {
      print('Error guardando PDF: $e');
      rethrow;
    }
  }

  // Limpia archivos PDF antiguos de la carpeta temporal (más de 1 hora)
  static Future<void> limpiarPdfsAntiguos() async {
    if (kIsWeb) return;
    try {
      final tempDir = await _getTemporaryDirectory();
      final directory = Directory(tempDir.path);
      final ahora = DateTime.now();
      final unaHoraAtras = ahora.subtract(const Duration(hours: 1));

      // Listar archivos PDF
      final pdfFiles = directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.pdf'))
          .toList();

      // Eliminar solo PDFs más antiguos de 1 hora
      for (var file in pdfFiles) {
        final modified = file.statSync().modified;
        if (modified.isBefore(unaHoraAtras)) {
          await file.delete();
          print('Eliminado (antiguo): ${file.path}');
        }
      }
    } catch (e) {
      print('Error limpiando PDFs: $e');
    }
  }

  // Obtiene la ruta del último PDF generado
  static Future<String?> obtenerUltimoPdf() async {
    if (kIsWeb) return null;
    try {
      final tempDir = await _getTemporaryDirectory();
      final directory = Directory(tempDir.path);

      final pdfFiles = directory
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.pdf'))
          .toList();

      if (pdfFiles.isEmpty) return null;

      // Ordenar por fecha de modificación (más reciente primero)
      pdfFiles.sort((a, b) =>
          b.statSync().modified.compareTo(a.statSync().modified));

      return pdfFiles.first.path;
    } catch (e) {
      print('Error obteniendo último PDF: $e');
      return null;
    }
  }
}
