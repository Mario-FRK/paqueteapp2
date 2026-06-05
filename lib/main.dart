import 'package:flutter/material.dart';
import 'package:paqueteapp/pages/AdmiGrupos.dart';
import 'package:paqueteapp/pages/AdmiLugares.dart';
import 'pages/HomeScreen.dart';
import 'pages/login_screen.dart';
import 'providers/preferen_usr.dart';
import 'services/supabase_config.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.initialize();
  final preferencesService = PreferencesUsr();
  final user = await preferencesService.getUser();
  final bool isLoggedIn = await _isLoggedIn();
  runApp(MyApp(user: user, isLoggedIn: isLoggedIn));
}

class MyApp extends StatelessWidget {
  final Map<String, String?> user;
  final bool isLoggedIn;
  const MyApp({super.key, required this.user, required this.isLoggedIn});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Supabase Auth',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.blue),
      home: isLoggedIn ? HomeScreen() : LoginScreen(),
      routes: {
        '/home': (context) => HomeScreen(),
        '/loguin': (context) => LoginScreen(),
        '/grupos': (context) => GruposScreen(),
        '/lugares': (context) => LugaresScreen(),
      },
    );
  }
}

Future<bool> _isLoggedIn() async {
  final user = await SupabaseConfig.client.auth.currentUser;
  return user != null;
}
