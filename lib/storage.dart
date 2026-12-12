import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const String kStorageKey = 'karunya.travel.v1';
const int kSchemaVersion = 3;

class AppState {
  const AppState({
    required this.visits,
    required this.booked,
    required this.dateOverrides,
  });

  final List<CampVisit> visits;
  final Map<String, bool> booked;
  final Map<String, String> dateOverrides; // legId -> YYYY-MM-DD

  AppState copyWith({
    List<CampVisit>? visits,
    Map<String, bool>? booked,
    Map<String, String>? dateOverrides,
  }) =>
      AppState(
        visits: visits ?? this.visits,
        booked: booked ?? this.booked,
        dateOverrides: dateOverrides ?? this.dateOverrides,
      );

  Map<String, dynamic> toJson() => {
        'schemaVersion': kSchemaVersion,
        'visits': visits.map((v) => v.toJson()).toList(),
        'booked': booked,
        'dateOverrides': dateOverrides,
        'lastUpdated': DateTime.now().toIso8601String(),
      };

  static AppState fromJson(Map<String, dynamic> data) {
    final visits = (data['visits'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => CampVisit.fromJson(Map<String, dynamic>.from(e)))
        .toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        final byCity = a.placeLabel.compareTo(b.placeLabel);
        if (byCity != 0) return byCity;
        return a.doctor.compareTo(b.doctor);
      });

    final booked = _normalizeBoolMap(data['booked']);
    // Backward compat: old key was 'dates'.
    final dateOverrides = _normalizeStringMap(
      data['dateOverrides'] ?? data['dates'],
    );

    return AppState(visits: visits, booked: booked, dateOverrides: dateOverrides);
  }

  static Map<String, bool> _normalizeBoolMap(Object? raw) {
    if (raw is! Map) return <String, bool>{};
    final out = <String, bool>{};
    for (final entry in raw.entries) {
      final key = _normalizeLegIdKey(entry.key.toString());
      final value = entry.value;
      if (value is bool) out[key] = value;
    }
    return out;
  }

  static Map<String, String> _normalizeStringMap(Object? raw) {
    if (raw is! Map) return <String, String>{};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final key = _normalizeLegIdKey(entry.key.toString());
      final value = entry.value;
      if (value is String && DateTime.tryParse(value) != null) {
        // Store as date-only ISO (YYYY-MM-DD) for stability.
        final dt = DateTime.tryParse(value);
        if (dt != null) out[key] = dateKey(dateOnly(dt));
      }
    }
    return out;
  }

  /// Best-effort migration for old leg IDs whose doctor name wasn't normalized.
  /// Old format: "Doctor|FROM-TO|YYYY-MM-DD" (3 pipe-separated parts).
  static String _normalizeLegIdKey(String key) {
    final parts = key.split('|');
    if (parts.length != 3) return key;
    if (parts[0].startsWith('doctor:')) return key;
    final doctor = normalizeDoctorName(parts[0]);
    final route = parts[1];
    final date = parts[2];
    // Normalize date part to YYYY-MM-DD if it's a full ISO string.
    final parsed = DateTime.tryParse(date);
    final datePart = parsed != null ? dateKey(dateOnly(parsed)) : date;
    return '$doctor|$route|$datePart';
  }
}

enum LoadStatus { fresh, loaded, corrupt }

class LoadResult {
  const LoadResult({
    required this.state,
    required this.status,
    this.error,
    this.rawBackup,
  });

  final AppState state;
  final LoadStatus status;
  final String? error;
  final String? rawBackup;
}

class AppStorage {
  Future<LoadResult> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kStorageKey);
    if (raw == null) {
      return LoadResult(state: _demoState(), status: LoadStatus.fresh);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored data is not a JSON object.');
      }
      return LoadResult(
        state: AppState.fromJson(decoded),
        status: LoadStatus.loaded,
      );
    } catch (e) {
      // Do NOT silently replace corrupted data with demo data.
      return LoadResult(
        state: _emptyState(),
        status: LoadStatus.corrupt,
        error: e.toString(),
        rawBackup: raw,
      );
    }
  }

  Future<void> save(AppState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kStorageKey, jsonEncode(state.toJson()));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kStorageKey);
  }

  /// Exports the current state as a pretty JSON string (for backup/share).
  String exportJson(AppState state) =>
      const JsonEncoder.withIndent('  ').convert(state.toJson());

  /// Imports state from a JSON string. Throws FormatException on invalid input.
  AppState importJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup file is not a JSON object.');
    }
    final state = AppState.fromJson(decoded);
    if (state.visits.isEmpty && (decoded['visits'] as List?)?.isNotEmpty == true) {
      throw const FormatException('Backup contained visits but none could be read.');
    }
    return state;
  }

  AppState _demoState() => AppState(
        visits: demoDecemberVisits(),
        booked: const {},
        dateOverrides: const {},
      );

  AppState _emptyState() => const AppState(
        visits: [],
        booked: {},
        dateOverrides: {},
      );
}

/// Demo plan matching the December 2026 tour plan from the README.
List<CampVisit> demoDecemberVisits() => [
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musthafa', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 17), city: CampCity.thrissur),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musthafa', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 29), city: CampCity.trivandrum),
    ];

/// Reconciles booking/override state against a new set of legs.
/// Keeps only entries whose leg IDs still exist. Returns counts for UI feedback.
class ReconcileResult {
  const ReconcileResult({
    required this.booked,
    required this.dateOverrides,
    required this.keptBooked,
    required this.droppedBooked,
    required this.keptOverrides,
    required this.droppedOverrides,
  });

  final Map<String, bool> booked;
  final Map<String, String> dateOverrides;
  final int keptBooked;
  final int droppedBooked;
  final int keptOverrides;
  final int droppedOverrides;
}

ReconcileResult reconcileState({
  required List<TicketLeg> newLegs,
  required Map<String, bool> previousBooked,
  required Map<String, String> previousDateOverrides,
}) {
  final validIds = newLegs.map((l) => l.id).toSet();
  final booked = <String, bool>{};
  final overrides = <String, String>{};
  var keptBooked = 0;
  var droppedBooked = 0;
  var keptOverrides = 0;
  var droppedOverrides = 0;

  for (final entry in previousBooked.entries) {
    if (validIds.contains(entry.key)) {
      booked[entry.key] = entry.value;
      if (entry.value) keptBooked++;
    } else if (entry.value) {
      droppedBooked++;
    }
  }
  for (final entry in previousDateOverrides.entries) {
    if (validIds.contains(entry.key)) {
      overrides[entry.key] = entry.value;
      keptOverrides++;
    } else {
      droppedOverrides++;
    }
  }

  return ReconcileResult(
    booked: booked,
    dateOverrides: overrides,
    keptBooked: keptBooked,
    droppedBooked: droppedBooked,
    keptOverrides: keptOverrides,
    droppedOverrides: droppedOverrides,
  );
}
