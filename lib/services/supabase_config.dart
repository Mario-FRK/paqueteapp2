import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String supabaseUrl = 'https://pqmayvaipyflzhcwiwst.supabase.co';
  static const String anonKey = 'sb_publishable_d4zQsiYIYmP-NfaK9gTZ8Q_WFcoGj3m';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: anonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}
