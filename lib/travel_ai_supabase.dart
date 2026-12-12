import 'package:supabase_flutter/supabase_flutter.dart';

import 'travel_ai.dart';

/// The provider key is never present in the Flutter application.
class SupabaseTravelAiClient implements TravelAiClient {
  SupabaseTravelAiClient(this.clientProvider, {this.timeout = const Duration(seconds: 20)});
  final SupabaseClient? Function() clientProvider;
  final Duration timeout;

  @override
  bool get isAvailable => clientProvider() != null;

  Future<Object?> _invoke(String action, Map<String, dynamic> payload) async {
    final client = clientProvider();
    if (client == null) throw StateError('AI requires a signed-in Supabase session.');
    final response = await client.functions.invoke('travel-ai', body: {'action': action, ...payload}).timeout(timeout);
    if (response.status < 200 || response.status >= 300) throw StateError('AI service returned ${response.status}.');
    return response.data;
  }

  @override
  Future<Object?> understand(Map<String, dynamic> payload) => _invoke('understand', payload);

  @override
  Future<Object?> review(Map<String, dynamic> payload) => _invoke('review', payload);
}
