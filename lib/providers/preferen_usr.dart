import 'package:shared_preferences/shared_preferences.dart';

class PreferencesUsr {
  static const String _userIdKey = 'userId';
  static const String _userNameKey = 'userName';
  static const String _userTelefonoKey = 'userTel';
  static const String _userTipoKey = 'userTipo';
  static const String _userclaveKey = 'userclaveF';

  Future<void> saveUser(String id, String name, String telefono, String tipo,
      String claveF) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userIdKey, id);
    await prefs.setString(_userNameKey, name);
    await prefs.setString(_userTelefonoKey, telefono);
    await prefs.setString(_userTipoKey, tipo);
    await prefs.setString(_userclaveKey, claveF);
  }

  Future<Map<String, String?>> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'id': prefs.getString(_userIdKey),
      'name': prefs.getString(_userNameKey),
      'telefono': prefs.getString(_userTelefonoKey),
      'tipo': prefs.getString(_userTipoKey),
      'claveF': prefs.getString(_userclaveKey),
    };
  }

  Future<void> clearUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }
}
