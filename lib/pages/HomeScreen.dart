import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:paqueteapp/pages/AdminPage.dart';
import 'package:paqueteapp/pages/MenuIni.dart';
import 'package:paqueteapp/pages/MonitorScreen.dart';
import 'package:paqueteapp/pages/NuevoPaq.dart';
import 'package:paqueteapp/pages/PaquetesAdmin.dart';
import 'package:paqueteapp/pages/loandingpage.dart';
import '../providers/preferen_usr.dart';
import '../services/supabase_service.dart';
import '../services/outbox_service.dart';
import '../services/sync_service.dart';

class HomeScreen extends StatefulWidget {
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final SupabaseService _supabaseService = SupabaseService();
  int _paginaActual = 0;
  String _userType = '';
  String _userName = '';
  bool _isLoading = true; // Estado de carga
  late List<Widget> _paginas = [];
  late List<BottomNavigationBarItem> _navigationItems = [];

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    final preferencesService = PreferencesUsr();
    final userData = await preferencesService.getUser();

    setState(() {
      _userName =
          userData['name'] ?? 'Usuario'; // Asegúrate de usar la clave correcta
      _userType = userData['tipo'] ?? '';

      _initializePagesAndNavigationItems();
    });

    _initializePagesAndNavigationItems();

    // Subida automática de lo capturado sin red (conectividad + Realtime +
    // timer) y descarga de datos frescos.
    OutboxService.iniciarAutoSync();
    SyncService.sincronizarPaquetes().catchError((_) => SyncResult(paquetes: 0, grupos: 0));

    setState(() {
      _isLoading = false;
    });
  }

  void _initializePagesAndNavigationItems() {
    setState(() {
      // Inicializa las páginas base
      _paginas = [
        const MenuIni(),
        const NuevoPaq(),
      ];

      // Inicializa los ítems de navegación base
      _navigationItems = [
        const BottomNavigationBarItem(
          icon: Icon(Icons.home),
          label: 'Inicio',
        ),
        const BottomNavigationBarItem(
          icon: Icon(Icons.add_box),
          label: 'Nuevo Paquete',
        ),
      ];

      _paginas.add(const PaquetesAdmin()); // Agrega la página de ventas
      _navigationItems.add(
        const BottomNavigationBarItem(
          icon: Icon(Icons.monetization_on),
          label: 'Paquetes',
        ),
      );
    });

    // Monitor en vivo: en web para todos; en móvil/tablet solo no-Paqueteros
    if (kIsWeb || _userType != 'Paquetero') {
      _paginas.add(const MonitorScreen());
      _navigationItems.add(
        const BottomNavigationBarItem(
          icon: Icon(Icons.monitor_heart_outlined),
          label: 'Monitor',
        ),
      );
    }

    // Agregar páginas e ítems adicionales según el tipo de usuario
    if (_userType != 'Paquetero') {
      _paginas.add(const AdminPage()); // Agrega la página de productos
      _navigationItems.add(
        const BottomNavigationBarItem(
          icon: Icon(Icons.toll),
          label: 'Administrador',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      // Muestra la pantalla de carga mientras se están cargando los datos
      return const LoadingScreen();
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Color.fromARGB(246, 0, 160, 253),
        title: const Text('Mex Expres'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.0),
            child: Center(
              child: Text(
                'Hola, $_userName ', // Nombre del usuario estático
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _supabaseService.logout(context),
          ),
        ],
      ),
      // En tablet/web el contenido no se estira a todo lo ancho: se centra
      // con un máximo de 900 px (en teléfono no cambia nada).
      body: _paginas.isNotEmpty
          ? Center(
              child: ConstrainedBox(
                // El monitor (tabla) usa todo el ancho; el resto se limita
                constraints: BoxConstraints(
                    maxWidth: _paginas[_paginaActual] is MonitorScreen
                        ? double.infinity
                        : 900),
                child: _paginas[_paginaActual],
              ),
            )
          : const Center(child: CircularProgressIndicator()),
      bottomNavigationBar: BottomNavigationBar(
        selectedItemColor: const Color.fromARGB(255, 0, 0, 0),
        unselectedItemColor: Colors.white,
        backgroundColor: Color.fromARGB(246, 0, 160, 253),
        type: BottomNavigationBarType.fixed,
        onTap: (index) async {
          await _handlePageChange(index);
        },
        currentIndex: _paginaActual,
        items: _navigationItems,
      ),
    );
  }

  Future<void> _handlePageChange(int index) async {
    if (_paginaActual == 1 && index != 1) {
      // Verifica si estás en NuevaVenta y cambiando a otra página
      final bool? shouldNavigate = await _showExitConfirmation();
      if (shouldNavigate == true) {
        setState(() {
          _paginaActual = index;
        });
      }
    } else {
      setState(() {
        _paginaActual = index;
      });
    }
  }

  Future<bool?> _showExitConfirmation() async {
    return await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Confirmar Salida'),
          content: const Text(
              '¿Estás seguro de que deseas salir? La compra se cancelará.'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('No'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sí'),
            ),
          ],
        );
      },
    );
  }
}
