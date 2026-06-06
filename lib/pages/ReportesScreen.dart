import 'package:flutter/material.dart';
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/models/PaquetesModel.dart';
import 'package:paqueteapp/models/LugarModel.dart';
import 'package:paqueteapp/services/supabase_service.dart';
import 'package:paqueteapp/services/pdf_service.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class ReportesScreen extends StatefulWidget {
  const ReportesScreen({super.key});

  @override
  State<ReportesScreen> createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  final _supabaseService = SupabaseService();

  List<Grupo> grupos = [];
  Grupo? grupoSeleccionado;
  List<Paquete> paquetes = [];
  Map<String, String> lugaresNombres = {}; // Para mapear lugarId -> nombre
  Map<String, List<Paquete>> paquetesAgrupados = {}; // Paquetes agrupados por lugar
  bool _cargando = true;

  // Helper para extraer productos del JSON
  String _extraerProductos(List<dynamic>? productos) {
    if (productos == null || productos.isEmpty) return 'Sin productos';

    // DEBUG: Mostrar qué está llegando
    print('DEBUG Productos recibidos: $productos');
    print('DEBUG Tipo: ${productos.runtimeType}');
    if (productos.isNotEmpty) {
      print('DEBUG Primer item: ${productos.first}');
      print('DEBUG Primer item tipo: ${productos.first.runtimeType}');
    }

    return productos.map((prod) {
      if (prod is Map<String, dynamic>) {
        final cantidad = prod['cantidad'] ?? 1;
        final nombre = prod['nombre'] ?? 'Sin nombre';
        print('DEBUG Producto parseado: $cantidad x $nombre');
        return '$cantidad x $nombre';
      }
      print('DEBUG Producto NO es Map: $prod (tipo: ${prod.runtimeType})');
      return '';
    }).where((s) => s.isNotEmpty).join(', ');
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _cargarGrupos();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _cargarGrupos() async {
    try {
      final gruposData = await _supabaseService.obtenerGruposActivos();
      final lugaresData = await _supabaseService.obtenerLugares();

      // Mapear lugares para referencia rápida
      for (var lugar in lugaresData) {
        lugaresNombres[lugar.idClav] = lugar.nombre;
      }

      setState(() {
        grupos = gruposData;
        if (grupos.isNotEmpty) {
          grupoSeleccionado = grupos.first;
          _cargarPaquetes();
        } else {
          _cargando = false;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
      setState(() => _cargando = false);
    }
  }

  Future<void> _cargarPaquetes() async {
    if (grupoSeleccionado == null) return;
    setState(() => _cargando = true);
    try {
      // Usar método que ordena por lugar
      final paq = await _supabaseService.obtenerPaquetesPorLugar(
        grupoId: grupoSeleccionado!.idGrupo,
      );

      // Agrupar por lugar
      final agrupados = <String, List<Paquete>>{};
      for (var p in paq) {
        final lugarNombre = lugaresNombres[p.lugarId] ?? 'Sin lugar';
        agrupados.putIfAbsent(lugarNombre, () => []).add(p);
      }

      setState(() {
        paquetes = paq;
        paquetesAgrupados = agrupados;
        _cargando = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
      setState(() => _cargando = false);
    }
  }

  Future<void> _exportarPDF(String tipo) async {
    try {
      final pdf = pw.Document();

      // Header
      final fecha = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
      final titulo = tipo == 'completo'
          ? 'Reporte Completo'
          : tipo == 'productos'
              ? 'Reporte de Productos'
              : 'Reporte Madison';

      // Obtener datos filtrados
      Map<String, List<Paquete>> datosFiltrados = paquetesAgrupados;
      if (tipo == 'madison') {
        // Filtramos solo Madison
        datosFiltrados = {
          'Madison': paquetes
              .where((p) => lugaresNombres[p.lugarId]?.toLowerCase().contains('madison') ?? false)
              .toList()
        };
      }

      pdf.addPage(
        pw.Page(
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'MEX EXPRESS - $titulo',
                  style:
                      pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  'Grupo: ${grupoSeleccionado?.nombreGrup ?? "N/A"} | Fecha: $fecha',
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.SizedBox(height: 15),
                _construirTablaPDF(tipo, datosFiltrados),
              ],
            );
          },
        ),
      );

      // Generar nombre de archivo
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final nombreArchivo = 'reportes_${tipo}_$timestamp';

      // Mostrar diálogo de cargando
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Generando PDF...')),
        );
      }

      // Guardar y abrir
      await PdfService.generarYAbrirPdf(
        pdf: pdf,
        nombreArchivo: nombreArchivo,
      );

      // Limpiar PDFs antiguos en background
      PdfService.limpiarPdfsAntiguos();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  pw.Widget _construirTablaPDF(String tipo, Map<String, List<Paquete>> datosFiltrados) {
    List<List<String>> data = [];
    List<String> columnas = [];

    if (tipo == 'completo') {
      columnas = ['Clave', 'Cliente', 'Teléfono', 'Productos', 'Libras', 'Costo'];
    } else if (tipo == 'productos') {
      columnas = ['Clave', 'Cliente', 'Productos'];
    } else {
      columnas = ['Clave', 'Cliente', 'Teléfono', 'Productos', 'Libras', 'Costo'];
    }

    datosFiltrados.forEach((lugar, paquetesList) {
      if (paquetesList.isNotEmpty) {
        // Header del lugar
        List<String> headerLugar = [lugar + ' (${paquetesList.length})'];
        headerLugar.addAll(List.filled(columnas.length - 1, ''));
        data.add(headerLugar);

        // Filas de paquetes
        for (var p in paquetesList) {
          final productos = _extraerProductos(p.productos);

          List<String> fila = [];
          fila.add(p.idPaq);
          fila.add(p.clienteNom ?? '');

          if (tipo == 'completo' || tipo == 'madison') {
            fila.add(p.telCli ?? '');
          }

          fila.add(productos);

          if (tipo == 'completo' || tipo == 'madison') {
            fila.add(p.peso?.toString() ?? '0');
            fila.add('\$${(p.total ?? 0).toStringAsFixed(2)}');
          }

          data.add(fila);
        }
      }
    });

    return pw.TableHelper.fromTextArray(
      headers: columnas,
      data: data,
      cellHeight: 15,
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
      cellStyle: const pw.TextStyle(fontSize: 8),
      headerDecoration:
          pw.BoxDecoration(color: const PdfColor.fromInt(0xFF0094FC)),
      headerAlignment: pw.Alignment.centerLeft,
      headerPadding: pw.EdgeInsets.all(3),
      cellPadding: pw.EdgeInsets.all(2),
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
        title: const Text('Reportes', style: TextStyle(fontWeight: FontWeight.bold)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(120),
          child: Column(
            children: [
              // Selector de Grupo
              Padding(
                padding: const EdgeInsets.all(12),
                child: DropdownButton<Grupo>(
                  isExpanded: true,
                  value: grupoSeleccionado,
                  items: grupos.map((g) {
                    return DropdownMenuItem(
                      value: g,
                      child: Text(g.nombreGrup),
                    );
                  }).toList(),
                  onChanged: (Grupo? newGrupo) {
                    if (newGrupo != null) {
                      setState(() => grupoSeleccionado = newGrupo);
                      _cargarPaquetes();
                    }
                  },
                ),
              ),
              // TabBar
              TabBar(
                controller: _tabController,
                labelColor: Colors.blue,
                unselectedLabelColor: Colors.grey,
                indicatorColor: Colors.blue,
                tabs: const [
                  Tab(text: 'Completo'),
                  Tab(text: 'Productos'),
                  Tab(text: 'Madison'),
                ],
              ),
            ],
          ),
        ),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _construirVistaTabla('completo'),
                _construirVistaTabla('productos'),
                _construirVistaTabla('madison'),
              ],
            ),
    );
  }

  Widget _construirVistaTabla(String tipo) {
    // Filtrar datos según el tipo
    Map<String, List<Paquete>> datosFiltrados = paquetesAgrupados;
    if (tipo == 'madison') {
      datosFiltrados = {
        'Madison': paquetes
            .where((p) => lugaresNombres[p.lugarId]?.toLowerCase().contains('madison') ?? false)
            .toList()
      };
    }

    List<String> columnas = [];
    if (tipo == 'completo') {
      columnas = ['Clave', 'Cliente', 'Teléfono', 'Productos', 'Libras', 'Costo'];
    } else if (tipo == 'productos') {
      columnas = ['Clave', 'Cliente', 'Productos'];
    } else {
      columnas = ['Clave', 'Cliente', 'Teléfono', 'Productos', 'Libras', 'Costo'];
    }

    // Construir lista de filas con headers de lugar
    List<DataRow> allRows = [];
    datosFiltrados.forEach((lugar, paquetesList) {
      if (paquetesList.isNotEmpty) {
        // Agregar header del lugar (fila de color diferente)
        allRows.add(
          DataRow(
            color: MaterialStateProperty.all(Colors.blue.shade100),
            cells: [
              DataCell(Text('$lugar (${paquetesList.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold)))
            ]..addAll(List.filled(
                columnas.length - 1, const DataCell(Text('')),
              )),
          ),
        );

        // Agregar filas de paquetes
        for (var p in paquetesList) {
          final productos = _extraerProductos(p.productos);

          List<DataCell> cells = [];
          cells.add(DataCell(Text(p.idPaq)));
          cells.add(DataCell(Text(p.clienteNom ?? '')));

          if (tipo == 'completo' || tipo == 'madison') {
            cells.add(DataCell(Text(p.telCli ?? '')));
          }

          cells.add(DataCell(Text(productos)));

          if (tipo == 'completo' || tipo == 'madison') {
            cells.add(DataCell(Text(p.peso?.toString() ?? '0')));
            cells.add(DataCell(Text('\$${(p.total ?? 0).toStringAsFixed(2)}')));
          }

          allRows.add(DataRow(cells: cells));
        }
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton.icon(
            onPressed: () => _exportarPDF(tipo),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Exportar PDF'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: columnas
                  .map((col) => DataColumn(label: Text(col)))
                  .toList(),
              rows: allRows,
            ),
          ),
        ),
      ],
    );
  }
}
