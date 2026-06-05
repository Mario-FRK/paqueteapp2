import 'package:flutter/material.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel de Administración'),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
          children: [
            _buildAdminButton(
              context,
              icon: Icons.calendar_view_week,
              label: 'Grupos / Semanas',
              onTap: () {
                Navigator.pushNamed(context, '/grupos');
              },
            ),
            _buildAdminButton(
              context,
              icon: Icons.place,
              label: 'Lugares',
              onTap: () {
                Navigator.pushNamed(context, '/lugares');
              },
            ),
            _buildAdminButton(
              context,
              icon: Icons.inventory,
              label: 'Productos',
              onTap: () {
                // Navegar a productos
              },
            ),
            _buildAdminButton(
              context,
              icon: Icons.people,
              label: 'Clientes',
              onTap: () {
                // Navegar a clientes
              },
            ),
            _buildAdminButton(
              context,
              icon: Icons.person,
              label: 'Usuarios',
              onTap: () {
                // Navegar a usuarios
              },
            ),
            _buildAdminButton(
              context,
              icon: Icons.list,
              label: 'Listas',
              onTap: () {
                // Navegar a usuarios
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminButton(BuildContext context,
      {required IconData icon,
      required String label,
      required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.blue.shade50,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: Colors.blueAccent),
            const SizedBox(height: 12),
            Text(
              label,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
