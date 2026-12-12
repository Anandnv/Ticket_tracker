import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'storage.dart';
import 'supabase_config.dart';

/// Encodes visits without dropping optional manual-route fields.
List<Map<String, dynamic>> encodeWorkspaceVisits(List<CampVisit> visits) => visits
    .map((visit) => {...visit.toJson(), 'date': dateKey(visit.date)})
    .toList();

/// Reject invalid shared data rather than silently deleting visits on next sync.
List<CampVisit> decodeWorkspaceVisits(Object? raw) {
  if (raw == null) return <CampVisit>[];
  if (raw is! List) throw const FormatException('Shared visits must be a list.');
  final visits = <CampVisit>[];
  for (final item in raw) {
    if (item is! Map) throw const FormatException('Invalid shared visit.');
    final visit = CampVisit.fromJson(Map<String, dynamic>.from(item));
    if (visit.doctor.isEmpty) throw const FormatException('Shared visit has no doctor.');
    visits.add(visit);
  }
  return visits;
}

/// An existing empty shared row is a real plan, not a missing workspace.
/// When this device has local data, ask before replacing it with that empty row.
enum RemotePlanDecision { noSharedState, applyShared, confirmEmptyShared }

RemotePlanDecision decideRemotePlan(AppState? remote, AppState local) {
  if (remote == null) return RemotePlanDecision.noSharedState;
  bool hasData(AppState state) => state.visits.isNotEmpty ||
      state.booked.isNotEmpty || state.dateOverrides.isNotEmpty;
  if (!hasData(remote) && hasData(local)) {
    return RemotePlanDecision.confirmEmptyShared;
  }
  return RemotePlanDecision.applyShared;
}

class SyncResult {
  const SyncResult({required this.ok, this.message, this.state});

  final bool ok;
  final String? message;
  final AppState? state;
}

class SupabaseSyncService {
  static bool _initialized = false;

  static bool get isInitialized => _initialized;
  bool get isConfigured => SupabaseConfig.isConfigured;
  bool get isReady => SupabaseConfig.isConfigured && _initialized;

  SupabaseClient get _client => Supabase.instance.client;
  SupabaseClient? get authenticatedClient => isReady && isSignedIn ? _client : null;

  User? get currentUser {
    if (!isReady) return null;
    return _client.auth.currentUser;
  }

  Session? get currentSession {
    if (!isReady) return null;
    return _client.auth.currentSession;
  }

  bool get isSignedIn => currentUser != null;

  Stream<AuthState>? get authStateChanges {
    if (!isReady) return null;
    return _client.auth.onAuthStateChange;
  }

  RealtimeChannel? _channel;

  static Future<void> initialize() async {
    if (!SupabaseConfig.isConfigured || _initialized) return;
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
    _initialized = true;
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) {
    return _client.auth.signUp(email: email, password: password);
  }

  Future<void> signOut() async {
    unsubscribe();
    await _client.auth.signOut();
  }

  Future<SyncResult> fetchWorkspaceState() async {
    if (!isReady) {
      return const SyncResult(ok: false, message: 'Supabase is not configured.');
    }
    if (!isSignedIn) {
      return const SyncResult(ok: false, message: 'Not signed in.');
    }
    try {
      final row = await _client
          .from('workspace_state')
          .select('visits, booked, date_overrides, updated_at')
          .eq('id', 'default')
          .maybeSingle();

      if (row == null) {
        return const SyncResult(ok: true, message: 'No shared workspace state yet.', state: null);
      }

      final state = _stateFromRow(Map<String, dynamic>.from(row));
      return SyncResult(ok: true, state: state);
    } catch (e) {
      return SyncResult(ok: false, message: 'Could not load shared data: $e');
    }
  }

  Future<SyncResult> pushWorkspaceState(AppState state) async {
    if (!isReady) {
      return const SyncResult(ok: false, message: 'Supabase is not configured.');
    }
    if (!isSignedIn) {
      return const SyncResult(ok: false, message: 'Not signed in.');
    }
    try {
      final userId = currentUser?.id;
      await _client.from('workspace_state').upsert({
        'id': 'default',
        'visits': encodeWorkspaceVisits(state.visits),
        'booked': state.booked,
        'date_overrides': state.dateOverrides,
        'updated_by': userId,
      });
      return const SyncResult(ok: true);
    } catch (e) {
      return SyncResult(ok: false, message: 'Could not sync to cloud: $e');
    }
  }

  /// Subscribes to realtime updates on the shared workspace row.
  /// Calls [onChange] with the latest state when a remote change arrives.
  void subscribe(void Function(AppState state) onChange) {
    if (!isReady || !isSignedIn) return;
    unsubscribe();
    _channel = _client
        .channel('workspace_state_changes')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'workspace_state',
          callback: (payload) {
            final record = payload.newRecord;
            if (record.isEmpty) return;
            try {
              final state = _stateFromRow(Map<String, dynamic>.from(record));
              onChange(state);
            } catch (_) {
              // Ignore malformed realtime payloads; next manual refresh will recover.
            }
          },
        )
        .subscribe();
  }

  void unsubscribe() {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        _client.removeChannel(channel);
      } catch (_) {
        // Ignore teardown errors.
      }
    }
  }

  AppState _stateFromRow(Map<String, dynamic> row) {
    final visits = decodeWorkspaceVisits(row['visits']);
    visits.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final byCity = a.placeLabel.compareTo(b.placeLabel);
      if (byCity != 0) return byCity;
      return a.doctor.compareTo(b.doctor);
    });

    final booked = <String, bool>{};
    final bookedRaw = row['booked'];
    if (bookedRaw is Map) {
      for (final entry in bookedRaw.entries) {
        if (entry.value is bool) {
          booked[entry.key.toString()] = entry.value as bool;
        }
      }
    }

    final dateOverrides = <String, String>{};
    final overridesRaw = row['date_overrides'];
    if (overridesRaw is Map) {
      for (final entry in overridesRaw.entries) {
        final value = entry.value;
        if (value is String) {
          final parsed = parseCalendarDate(value);
          if (parsed != null) {
            dateOverrides[entry.key.toString()] = dateKey(parsed);
          }
        }
      }
    }

    return AppState(visits: visits, booked: booked, dateOverrides: dateOverrides);
  }
}
