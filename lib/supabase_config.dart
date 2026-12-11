/// Supabase project configuration for the Karunya Camp Travel Desk.
///
/// The anon key is a public client key protected by Row Level Security (RLS).
/// Do NOT put a service_role key in this file.
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://oknfyhpxsytssvnssnpl.supabase.co',
  );

  // Legacy anon (public) key for client-side access. Protected by RLS.
  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9rbmZ5aHB4c3l0c3N2bnNzbnBsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY5ODAzMTUsImV4cCI6MjExMjU1NjMxNX0.8la2CB-7IY1Zf6Ic3jDrIHRUxz_IdRYbNIb0B_5KPY4',
  );

  static bool get isConfigured =>
      url.isNotEmpty &&
      anonKey.isNotEmpty &&
      url.contains('supabase.co');
}
