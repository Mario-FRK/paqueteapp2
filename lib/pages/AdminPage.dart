import 'package:flutter/material.dart';
import 'package:paqueteapp/pages/ClientesScreen.dart';
import 'package:paqueteapp/pages/UsuariosScreen.dart';
import 'package:paqueteapp/pages/ReportesScreen.dart';
import 'package:paqueteapp/pages/EtiquetasScreen.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
        title: const Text('Administración',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 1.1,
          children: [
            _boton(
              context,
              icon: Icons.calendar_view_week,
              label: 'Viajes',
              sublabel: 'Grupos / Semanas',
              color: const Color(0xFF1976D2),
              ruta: '/grupos',
            ),
            _boton(
              context,
              icon: Icons.location_on_outlined,
              label: 'Destinos',
              sublabel: 'Lugares y precios',
              color: const Color(0xFF388E3C),
              ruta: '/lugares',
            ),
            _boton(
              context,
              icon: Icons.people_outline,
              label: 'Clientes',
              sublabel: 'Lista y caché local',
              color: const Color(0xFF7B1FA2),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const ClientesScreen()),
              ),
            ),
            _boton(
              context,
              icon: Icons.person_outline,
              label: 'Usuarios',
              sublabel: 'Gestión de usuarios',
              color: const Color(0xFFF57C00),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const UsuariosScreen()),
              ),
            ),
            _boton(
              context,
              icon: Icons.assessment_outlined,
              label: 'Reportes',
              sublabel: 'Listas y datos',
              color: const Color(0xFF1565C0),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const ReportesScreen()),
              ),
            ),
            _boton(
              context,
              icon: Icons.local_shipping_outlined,
              label: 'Etiquetas',
              sublabel: 'Impresión de etiquetas',
              color: const Color(0xFFD32F2F),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const EtiquetasScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _boton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String sublabel,
    required Color color,
    String? ruta,
    VoidCallback? onTap,
    bool disabled = false,
  }) {
    return GestureDetector(
      onTap: disabled
          ? null
          : (onTap ?? () => Navigator.pushNamed(context, ruta!)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: disabled ? Colors.grey.shade100 : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: disabled
                  ? Colors.grey.shade200
                  : color.withAlpha(60),
              width: 1.5),
          boxShadow: disabled
              ? []
              : [
                  BoxShadow(
                      color: color.withAlpha(30),
                      blurRadius: 8,
                      offset: const Offset(0, 3))
                ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withAlpha(disabled ? 15 : 20),
                shape: BoxShape.circle,
              ),
              child: Icon(icon,
                  size: 32,
                  color: disabled ? Colors.grey.shade400 : color),
            ),
            const SizedBox(height: 10),
            Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: disabled ? Colors.grey.shade400 : Colors.black87)),
            const SizedBox(height: 2),
            Text(sublabel,
                style: TextStyle(
                    fontSize: 10,
                    color: disabled
                        ? Colors.grey.shade300
                        : Colors.black38)),
          ],
        ),
      ),
    );
  }
}
