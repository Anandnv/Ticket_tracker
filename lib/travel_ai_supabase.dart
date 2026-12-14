import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'travel_ai.dart';

/// The provider key is never present in the Flutter application.
class SupabaseTravelAiClient implements TravelAiClient {
  SupabaseTravelAiClient(this.clientProvider, {this.timeout = const Duration(seconds: 45)});
  final SupabaseClient? Function() clientProvider;
  final Duration timeout;

  @override
  bool get isAvailable => clientProvider() != null;

  Future<Object?> _invoke(String action, Map<String, dynamic> payload) async {
    final client = clientProvider();
    if (client == null) throw TravelAiException(AiUnavailableReason.signIn, diagnostic: aiLocalDiagnostic('sign_in'));
    final requestId = newAiRequestId();
    final stopwatch = Stopwatch()..start();
    try {
      final response = await client.functions.invoke('travel-ai', headers: {'x-ai-request-id': requestId}, body: {'action': action, ...payload}).timeout(timeout);
      if (response.status < 200 || response.status >= 300) {
        throw TravelAiException(aiFailureFromResponse(response.status, response.data), diagnostic: aiDiagnosticFromResponse(response.status, response.data, requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
      }
      return response.data;
    } on FunctionException catch (error) {
      throw TravelAiException(aiFailureFromResponse(error.status, error.details), diagnostic: aiDiagnosticFromResponse(error.status, error.details, requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
    } on TimeoutException {
      throw TravelAiException(AiUnavailableReason.timeout, diagnostic: aiLocalDiagnostic('timeout', requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
    } on AuthException {
      throw TravelAiException(AiUnavailableReason.sessionExpired, diagnostic: aiLocalDiagnostic('auth', requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
    } on FormatException {
      throw TravelAiException(AiUnavailableReason.invalidResponse, diagnostic: aiLocalDiagnostic('invalid_response', requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
    } on TravelAiException {
      rethrow;
    } catch (_) {
      throw TravelAiException(AiUnavailableReason.connection, diagnostic: aiLocalDiagnostic('connection', requestId: requestId, elapsedMs: stopwatch.elapsedMilliseconds));
    }
  }

  @override
  Future<Object?> understand(Map<String, dynamic> payload) => _invoke('understand', payload);

  @override
  Future<Object?> review(Map<String, dynamic> payload) => _invoke('review', payload);
}

String newAiRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Only known gateway codes and HTTP statuses are surfaced; never provider bodies or keys.
AiUnavailableReason aiFailureFromResponse(int status, Object? details) {
  final code = details is Map ? details['code'] : null;
  if (code is String) {
    switch (code) {
      case 'auth': return AiUnavailableReason.sessionExpired;
      case 'auth_unavailable': return AiUnavailableReason.authUnavailable;
      case 'not_configured': return AiUnavailableReason.notConfigured;
      case 'quota': return AiUnavailableReason.quota;
      case 'timeout': return AiUnavailableReason.timeout;
      case 'provider_auth': return AiUnavailableReason.providerAuth;
      case 'provider_model': return AiUnavailableReason.providerModel;
      case 'provider_request': return AiUnavailableReason.providerRequest;
      case 'provider_unavailable': return AiUnavailableReason.providerUnavailable;
      case 'provider': return AiUnavailableReason.providerError;
      case 'invalid_request':
      case 'invalid_json':
      case 'action':
      case 'method':
      case 'too_large': return AiUnavailableReason.invalidRequest;
      case 'invalid_ai_json':
      case 'invalid_ai_response': return AiUnavailableReason.invalidResponse;
    }
  }
  if (status == 0) return AiUnavailableReason.connection;
  if (status == 401 || status == 403) return AiUnavailableReason.sessionExpired;
  if (status == 404) return AiUnavailableReason.serviceUnavailable;
  if (status == 408 || status == 504) return AiUnavailableReason.timeout;
  if (status == 429) return AiUnavailableReason.quota;
  if (status >= 400 && status < 500) return AiUnavailableReason.invalidRequest;
  if (status >= 500) return AiUnavailableReason.serviceUnavailable;
  return AiUnavailableReason.unknown;
}
