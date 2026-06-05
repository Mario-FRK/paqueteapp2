import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:paqueteapp/models/GruposModel.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class GruposScreen extends StatefulWidget {
  @override
  _GruposScreenState createState() => _GruposScreenState();
}

class _GruposScreenState extends State<GruposScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _claveController = TextEditingController();
  final TextEditingController _nombreController = TextEditingController();
  DateTime? _fechaInicio;
  DateTime? _fechaFin;
  String _status = 'Activo';
  int _mesesFiltro = 1;
  String _claveGenerada = '';

  Future<void> _seleccionarFecha({required bool esInicio}) async {
    DateTime? fecha = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (fecha != null) {
      setState(() {
        if (esInicio) {
          _fechaInicio = fecha;
          _generarClave();
        } else {
          _fechaFin = fecha;
        }
      });
    }
  }

  List<Grupo> listaGrupos = [];

  void _mostrarDialogoCambioStatus(BuildContext context, Grupo grupo) async {
    final nuevoStatus = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cambiar estatus'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Activo'),
              onTap: () => Navigator.pop(context, 1),
            ),
            ListTile(
              title: const Text('Finalizado'),
              onTap: () => Navigator.pop(context, 2),
            ),
            ListTile(
              title: const Text('Cancelado'),
              onTap: () => Navigator.pop(context, 3),
            ),
          ],
        ),
      ),
    );

    if (nuevoStatus != null && nuevoStatus != grupo.status) {
      await SupabaseService().actualizarStatusGrupo(grupo.idGrupo, nuevoStatus);
      _cargarGrupos(); // refresca la lista
    }
  }

  String obtenerNombreStatus(int status) {
    switch (status) {
      case 1:
        return 'Activo';
      case 2:
        return 'Finalizado';
      case 3:
        return 'Cancelado';
      default:
        return 'Desconocido';
    }
  }

  void _generarClave() {
    if (_fechaInicio == null) return;

    final anio = _fechaInicio!.year % 100;
    final meses = [
      'ENE',
      'FEB',
      'MAR',
      'ABR',
      'MAY',
      'JUN',
      'JUL',
      'AGO',
      'SEP',
      'OCT',
      'NOV',
      'DIC'
    ];
    final mes = meses[_fechaInicio!.month - 1];

    final letras = _claveController.text
        .toUpperCase()
        .padRight(3, 'X'); // Asegura 3 letras

    setState(() {
      _claveGenerada = '${anio.toString().padLeft(2, '0')}$mes$letras';
    });
  }

  Future<void> _guardarGrupo() async {
    if (_formKey.currentState!.validate() &&
        _fechaInicio != null &&
        _fechaFin != null) {
      final nuevoGrupo = Grupo(
        idGrupo: _claveGenerada,
        nombreGrup: _nombreController.text.trim(),
        fechIni: _fechaInicio!,
        fechFin: _fechaFin!,
        status: _status == 'Activo' ? 1 : 0,
        fecCrea: DateTime.now(),
      );

      await SupabaseService().insertarGrupo(nuevoGrupo);

      setState(() {
        listaGrupos.insert(0, nuevoGrupo);
        _claveController.clear();
        _nombreController.clear();
        _fechaInicio = null;
        _fechaFin = null;
        _status = 'Activo';
      });
    }
  }

  Future<void> _cargarGrupos() async {
    try {
      final grupos = await SupabaseService().obtenerGrupos(meses: _mesesFiltro);

      setState(() {
        listaGrupos = grupos;
      });
    } catch (e) {
      print('Error al cargar grupos: $e');
    }
  }

  Timer? _bodegaTimer;

  @override
  void initState() {
    super.initState();
    _cargarGrupos();
    // Revisar cada minuto si alguna bodega está próxima a vencer
    _bodegaTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _verificarVencimientoBodega();
    });
  }

  @override
  void dispose() {
    _bodegaTimer?.cancel();
    super.dispose();
  }

  void _verificarVencimientoBodega() {
    for (final grupo in listaGrupos) {
      if (grupo.bodegaProximaAVencer && mounted) {
        _mostrarAvisoVencimiento(grupo);
      } else if (grupo.bodegaVencida && mounted) {
        SupabaseService().desactivarModoBodega(grupo.idGrupo);
        _cargarGrupos();
      }
    }
  }

  void _mostrarAvisoVencimiento(Grupo grupo) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.orange),
          const SizedBox(width: 8),
          const Text('Modo Bodega por vencer'),
        ]),
        content: Text(
          '${grupo.nombreGrup}\n\n'
          'El Modo Bodega se desactivará en ${grupo.minutosRestantesBodega} minutos.\n'
          '¿Deseas extender 5 horas más?',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              SupabaseService().desactivarModoBodega(grupo.idGrupo);
              _cargarGrupos();
            },
            child: const Text('Desactivar ahora'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              SupabaseService().activarModoBodega(grupo.idGrupo); // reset timer
              _cargarGrupos();
            },
            child: const Text('Extender 5 horas'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleModoBodega(Grupo grupo) async {
    if (grupo.modoBodega) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Desactivar Modo Bodega'),
          content: Text(
            '¿Desactivar el Modo Bodega para "${grupo.nombreGrup}"?\n\n'
            'Los paqueteros perderán acceso a edición.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Desactivar'),
            ),
          ],
        ),
      );
      if (confirm == true) {
        await SupabaseService().desactivarModoBodega(grupo.idGrupo);
        _cargarGrupos();
      }
    } else {
      await SupabaseService().activarModoBodega(grupo.idGrupo);
      _cargarGrupos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('🏭 Modo Bodega activo para ${grupo.nombreGrup} — 5 horas'),
          backgroundColor: Colors.green,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Administrar Grupos / Semanas")),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            children: [
              Card(
                color: const Color.fromARGB(255, 227, 233, 253),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text("Nuevo Grupo",
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text("Clave: $_claveGenerada",
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold)),
                            ),
                          ],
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
                                inputFormatters: [
                                  LengthLimitingTextInputFormatter(
                                      3), // Limita realmente la entrada
                                ],
                                validator: (value) =>
                                    value!.isEmpty ? 'Campo obligatorio' : null,
                                onChanged: (_) => _generarClave(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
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
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _seleccionarFecha(esInicio: true),
                                icon: const Icon(Icons.date_range, size: 16),
                                label: Text(
                                  _fechaInicio == null
                                      ? 'Fecha inicio'
                                      : '${_fechaInicio!.toLocal()}'
                                          .split(' ')[0],
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _seleccionarFecha(esInicio: false),
                                icon: const Icon(Icons.date_range, size: 16),
                                label: Text(
                                  _fechaFin == null
                                      ? 'Fecha fin'
                                      : '${_fechaFin!.toLocal()}'.split(' ')[0],
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed: _guardarGrupo,
                            icon: const Icon(Icons.save, size: 18),
                            label: const Text("Guardar",
                                style: TextStyle(fontSize: 13)),
                            style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10)),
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
                child: Text("Grupos Registrados",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: _mesesFiltro,
                      decoration: const InputDecoration(
                        labelText: 'Filtrar por últimos meses',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: List.generate(5, (index) {
                        final valor = index + 1;
                        return DropdownMenuItem<int>(
                          value: valor,
                          child: Text(
                              'Últimos $valor mes${valor > 1 ? "es" : ""}'),
                        );
                      }),
                      onChanged: (valor) {
                        if (valor != null) {
                          setState(() {
                            _mesesFiltro = valor;
                          });
                          _cargarGrupos(); // recarga con el filtro actualizado
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: listaGrupos.length,
                itemBuilder: (context, index) {
                  final grupo = listaGrupos[index];
                  return Card(
                    color: Colors.blue.shade50,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    elevation: 3,
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    child: ListTile(
                      title: Text(grupo.nombreGrup,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Clave: ${grupo.idGrupo}"),
                          Text(
                            "Del ${grupo.fechIni.toLocal().toString().split(' ')[0]} "
                            "al ${grupo.fechFin.toLocal().toString().split(' ')[0]}",
                          ),
                          Text("Status: ${obtenerNombreStatus(grupo.status)}"),
                        ],
                      ),
                      isThreeLine: true,
                      onLongPress: () {
                        _mostrarDialogoCambioStatus(context, grupo);
                      },
                      trailing: grupo.status == 1
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                GestureDetector(
                                  onTap: () => _toggleModoBodega(grupo),
                                  child: AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 200),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: grupo.modoBodega
                                          ? Colors.green
                                          : Colors.grey.shade300,
                                      borderRadius:
                                          BorderRadius.circular(20),
                                    ),
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            grupo.modoBodega
                                                ? Icons.warehouse
                                                : Icons.warehouse_outlined,
                                            size: 14,
                                            color: grupo.modoBodega
                                                ? Colors.white
                                                : Colors.black54,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            grupo.modoBodega
                                                ? '${grupo.minutosRestantesBodega}m'
                                                : 'Bodega',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: grupo.modoBodega
                                                    ? Colors.white
                                                    : Colors.black54),
                                          ),
                                        ]),
                                  ),
                                ),
                                if (grupo.bodegaProximaAVencer)
                                  const Text('¡Por vencer!',
                                      style: TextStyle(
                                          fontSize: 9, color: Colors.orange)),
                              ],
                            )
                          : null,
                    ),
                  );
                },
              )
            ],
          ),
        ),
      ),
    );
  }
}
