import 'package:flutter/material.dart';
import 'package:paqueteapp/models/UsuarioModel.dart';
import 'package:paqueteapp/services/supabase_service.dart';

class UsuariosScreen extends StatefulWidget {
  const UsuariosScreen({super.key});

  @override
  State<UsuariosScreen> createState() => _UsuariosScreenState();
}

class _UsuariosScreenState extends State<UsuariosScreen> {
  List<Map<String, dynamic>> _usuarios = [];
  bool _cargando = true;

  final _searchCtrl = TextEditingController();
  String _busqueda = '';

  @override
  void initState() {
    super.initState();
    _cargarUsuarios();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarUsuarios() async {
    setState(() => _cargando = true);
    try {
      final data = await SupabaseService().obtenerUsuarios();
      if (mounted) {
        setState(() => _usuarios = data);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
        ));
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _mostrarFormulario({
    Map<String, dynamic>? usuarioExistente,
  }) async {
    final emailCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final nombreCtrl = TextEditingController(
      text: usuarioExistente?['Nombre'] ?? '',
    );
    final telefonoCtrl = TextEditingController(
      text: usuarioExistente?['Telefono'] ?? '',
    );
    String rolSeleccionado =
        usuarioExistente?['RolUsr'] ?? Usuario.rolPaquetero;
    String paisSeleccionado = usuarioExistente != null
        ? Usuario.extraerPaisDeClave(
            usuarioExistente['ClaveFolio'] ?? '')
        : Usuario.paisMX;
    final formKey = GlobalKey<FormState>();
    bool guardando = false;

    final guardado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(16))),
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
                Row(children: [
                  Text(
                    usuarioExistente == null
                        ? 'Nuevo usuario'
                        : 'Editar usuario',
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ]),
                const SizedBox(height: 10),
                // Email (solo para nuevo)
                if (usuarioExistente == null)
                  TextFormField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Email (usuario)',
                      border: OutlineInputBorder(),
                      isDense: true,
                      prefixIcon: Icon(Icons.mail_outline, size: 18),
                    ),
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) {
                      if (v == null || v.isEmpty)
                        return 'Requerido';
                      if (!v.contains('@'))
                        return 'Email inválido';
                      return null;
                    },
                  ),
                if (usuarioExistente == null)
                  const SizedBox(height: 10),
                // Password (solo para nuevo)
                if (usuarioExistente == null)
                  TextFormField(
                    controller: passwordCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Contraseña',
                      border: OutlineInputBorder(),
                      isDense: true,
                      prefixIcon: Icon(Icons.lock_outline, size: 18),
                    ),
                    obscureText: true,
                    validator: (v) {
                      if (v == null || v.isEmpty)
                        return 'Requerida';
                      if (v.length < 6)
                        return 'Mínimo 6 caracteres';
                      return null;
                    },
                  ),
                if (usuarioExistente == null)
                  const SizedBox(height: 10),
                // Nombre
                TextFormField(
                  controller: nombreCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre completo',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon:
                        Icon(Icons.person_outline, size: 18),
                  ),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) =>
                      (v == null || v.isEmpty) ? 'Requerido' : null,
                ),
                const SizedBox(height: 10),
                // Teléfono
                TextFormField(
                  controller: telefonoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Teléfono (opcional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon:
                        Icon(Icons.phone_outlined, size: 18),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 10),
                // País (solo en creación)
                if (usuarioExistente == null)
                  DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText: 'País',
                      border: OutlineInputBorder(),
                      isDense: true,
                      prefixIcon:
                          Icon(Icons.public_outlined, size: 18),
                    ),
                    value: paisSeleccionado,
                    items: Usuario.paises
                        .map((p) => DropdownMenuItem(
                              value: p,
                              child: Text(
                                  p == 'MX'
                                      ? '🇲🇽 México'
                                      : '🇺🇸 USA'),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setS(() => paisSeleccionado = val);
                      }
                    },
                  ),
                if (usuarioExistente == null) const SizedBox(height: 10),
                // Rol
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Rol',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.security, size: 18),
                  ),
                  value: rolSeleccionado,
                  items: Usuario.roles
                      .map((r) => DropdownMenuItem(
                            value: r,
                            child: Text(r),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setS(() => rolSeleccionado = val);
                    }
                  },
                ),
                const SizedBox(height: 14),
                // Botón guardar
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: guardando
                        ? null
                        : () async {
                            if (!formKey.currentState!
                                .validate()) return;
                            setS(() => guardando = true);
                            try {
                              if (usuarioExistente ==
                                  null) {
                                // Crear
                                final id = await SupabaseService()
                                    .crearUsuario(
                                  email:
                                      emailCtrl.text
                                          .trim(),
                                  password:
                                      passwordCtrl.text,
                                  nombre:
                                      nombreCtrl.text
                                          .trim(),
                                  rol: rolSeleccionado,
                                  pais: paisSeleccionado,
                                  telefono: telefonoCtrl
                                          .text.isNotEmpty
                                      ? telefonoCtrl.text
                                      : null,
                                );
                                if (id != null) {
                                  if (ctx.mounted) {
                                    Navigator.pop(
                                        ctx, true);
                                  }
                                } else {
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(
                                            ctx)
                                        .showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Error al crear usuario'),
                                          backgroundColor:
                                              Colors
                                                  .red),
                                    );
                                  }
                                }
                              } else {
                                // Editar
                                await SupabaseService()
                                    .actualizarUsuario(
                                  id: usuarioExistente[
                                      'id'],
                                  nombre:
                                      nombreCtrl.text
                                          .trim(),
                                  rol: rolSeleccionado,
                                  telefono: telefonoCtrl
                                          .text.isNotEmpty
                                      ? telefonoCtrl.text
                                      : null,
                                );
                                if (ctx.mounted) {
                                  Navigator.pop(
                                      ctx, true);
                                }
                              }
                            } catch (e) {
                              setS(() => guardando = false);
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(
                                        ctx)
                                    .showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Error: $e'),
                                      backgroundColor:
                                          Colors.red),
                                );
                              }
                            }
                          },
                    icon: guardando
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child:
                                CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ))
                        : const Icon(Icons.save),
                    label: Text(
                        guardando
                            ? 'Guardando…'
                            : 'Guardar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (guardado == true) {
      _cargarUsuarios();
    }
  }

  List<Map<String, dynamic>> get _usuariosFiltrados {
    if (_busqueda.isEmpty) return _usuarios;
    final q = _busqueda.toLowerCase();
    return _usuarios
        .where((u) =>
            ((u['Nombre'] as String?)
                    ?.toLowerCase()
                    .contains(q) ??
                false) ||
            ((u['ClaveFolio'] as String?)
                    ?.toLowerCase()
                    .contains(q) ??
                false))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: Text(
            'Usuarios (${_usuarios.length})',
            style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16)),
      ),
      body: Column(children: [
        // Buscador
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (q) =>
                setState(() => _busqueda = q),
            decoration: InputDecoration(
              hintText:
                  'Buscar por nombre o clave…',
              prefixIcon:
                  const Icon(Icons.search, size: 18),
              suffixIcon: _busqueda.isNotEmpty
                  ? IconButton(
                      icon:
                          const Icon(Icons.clear,
                              size: 16),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() =>
                            _busqueda = '');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10),
              border: OutlineInputBorder(
                  borderRadius:
                      BorderRadius.circular(10)),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
        ),
        // Lista
        Expanded(
          child: _cargando
              ? const Center(
                  child:
                      CircularProgressIndicator())
              : _usuariosFiltrados.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment:
                            MainAxisAlignment
                                .center,
                        children: [
                          Icon(
                              Icons.person_outline,
                              size: 48,
                              color: Colors.grey
                                  .shade300),
                          const SizedBox(
                              height: 8),
                          Text(
                            _busqueda.isEmpty
                                ? 'Sin usuarios'
                                : 'Sin resultados',
                            style:
                                const TextStyle(
                                    color: Colors
                                        .black38),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets
                          .fromLTRB(12, 4, 12, 80),
                      itemCount: _usuariosFiltrados
                          .length,
                      separatorBuilder:
                          (_, __) =>
                              const SizedBox(height: 4),
                      itemBuilder: (_, i) {
                        final u =
                            _usuariosFiltrados[i];
                        return Card(
                          margin: EdgeInsets.zero,
                          elevation: 1,
                          shape:
                              RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius
                                          .circular(
                                              10)),
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets
                                    .symmetric(
                                    horizontal: 12,
                                    vertical: 6),
                            leading: CircleAvatar(
                              backgroundColor: const Color(
                                      0xFFF57C00)
                                  .withAlpha(25),
                              child: Text(
                                (u['Nombre']
                                        as String?)
                                    ?.substring(0, 1)
                                    .toUpperCase() ??
                                    '?',
                                style:
                                    const TextStyle(
                                  color: Color(
                                      0xFFF57C00),
                                  fontWeight:
                                      FontWeight
                                          .bold,
                                ),
                              ),
                            ),
                            title: Row(children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment
                                          .start,
                                  children: [
                                    Text(
                                      u['Nombre'] ??
                                          '',
                                      style:
                                          const TextStyle(
                                        fontWeight:
                                            FontWeight
                                                .w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      u['ClaveFolio'] ??
                                          '',
                                      style:
                                          TextStyle(
                                        fontSize: 11,
                                        color: Colors
                                            .black38,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets
                                    .symmetric(
                                    horizontal: 6,
                                    vertical: 2),
                                decoration:
                                    BoxDecoration(
                                  color: (u['RolUsr'] ==
                                          'Admin')
                                      ? Colors.red
                                          .shade100
                                      : Colors.blue
                                          .shade100,
                                  borderRadius:
                                      BorderRadius
                                          .circular(6),
                                ),
                                child: Text(
                                  u['RolUsr'] ??
                                      'Paquetero',
                                  style:
                                      TextStyle(
                                    fontSize: 10,
                                    fontWeight:
                                        FontWeight
                                            .bold,
                                    color: (u['RolUsr'] ==
                                            'Admin')
                                        ? Colors.red
                                        : Colors.blue,
                                  ),
                                ),
                              ),
                            ]),
                            trailing: Row(
                              mainAxisSize:
                                  MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons
                                        .edit_outlined,
                                    size: 18,
                                    color: Colors
                                        .black38,
                                  ),
                                  tooltip: 'Editar',
                                  onPressed: () =>
                                      _mostrarFormulario(
                                        usuarioExistente:
                                            u,
                                      ),
                                ),
                                PopupMenuButton(
                                  itemBuilder:
                                      (ctx) => [
                                    PopupMenuItem(
                                      child: const Row(
                                        children: [
                                          Icon(
                                            Icons
                                                .delete,
                                            size: 16,
                                            color: Colors
                                                .red,
                                          ),
                                          SizedBox(
                                              width:
                                                  8),
                                          Text(
                                              'Eliminar'),
                                        ],
                                      ),
                                      onTap: ()
                                          async {
                                        final confirma =
                                            await showDialog<
                                                bool>(
                                          context:
                                              context,
                                          builder:
                                              (ctx) =>
                                                  AlertDialog(
                                            title: const Text(
                                                '¿Eliminar usuario?'),
                                            content: Text(
                                              '${u['Nombre']} será eliminado del sistema.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(
                                                      ctx,
                                                      false,
                                                    ),
                                                child: const Text(
                                                    'Cancelar'),
                                              ),
                                              FilledButton(
                                                style: FilledButton
                                                    .styleFrom(
                                                  backgroundColor:
                                                      Colors
                                                          .red,
                                                ),
                                                onPressed: () =>
                                                    Navigator.pop(
                                                      ctx,
                                                      true,
                                                    ),
                                                child: const Text(
                                                    'Eliminar'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirma ==
                                                true &&
                                            mounted) {
                                          await SupabaseService()
                                              .eliminarUsuario(
                                            u['id'],
                                          );
                                          _cargarUsuarios();
                                          ScaffoldMessenger.of(
                                                  context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                  '✓ Usuario eliminado'),
                                              backgroundColor:
                                                  Colors
                                                      .green,
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ],
                                  icon: const Icon(
                                    Icons.more_vert,
                                    size: 18,
                                    color: Colors
                                        .black38,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ]),
      floatingActionButton:
          FloatingActionButton.extended(
        onPressed: () => _mostrarFormulario(),
        icon: const Icon(Icons.person_add),
        label: const Text('Nuevo usuario'),
      ),
    );
  }
}
