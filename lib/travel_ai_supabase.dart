import 'dart:async';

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
    if (client == null) throw const TravelAiException(AiUnavailableReason.signIn);
    try {
      final response = await client.functions.invoke('travel-ai', body: {'action': action, ...payload}).timeout(timeout);
      if (response.status < 200 || response.status >= 300) {
        throw TravelAiException(aiFailureFromResponse(response.status, response.data));
      }
      return response.data;
    } on FunctionException catch (error) {
      throw TravelAiException(aiFailureFromResponse(error.status, error.details));
    } on TimeoutException {
      throw const TravelAiException(AiUnavailableReason.timeout);
    } on AuthException {
      throw const TravelAiException(AiUnavailableReason.sessionExpired);
    } on FormatException {
      throw const TravelAiException(AiUnavailableReason.invalidResponse);
    } on TravelAiException {
      rethrow;
    } catch (_) {
      throw const TravelAiException(AiUnavailableReason.connection);
    }
  }

  @override
  Future<Object?> understand(Map<String, dynamic> payload) => _invoke('understand', payload);

  @override
  Future<Object?> review(Map<String, dynamic> payload) => _invoke('review', payload);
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
