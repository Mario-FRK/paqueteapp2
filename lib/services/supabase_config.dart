import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String supabaseUrl = 'https://clltymbpdvqqnshbpjkk.supabase.co';
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNsbHR5bWJwZHZxcW5zaGJwamtrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA1OTM2NzEsImV4cCI6MjA5NjE2OTY3MX0.aNkG1eVQq9h-_vuKxGsA7I9zRCRcZq1_guRle0TkeXU';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      anonKey: anonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}
