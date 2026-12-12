import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'travel_ai.dart';
import 'travel_resolution.dart';

class AliasSnapshot {
  const AliasSnapshot({this.doctors = const [], this.locationAliases = const [], this.doctorAliases = const []});
  final List<DoctorRecord> doctors;
  final List<LocationAlias> locationAliases;
  final List<DoctorAlias> doctorAliases;
}

class TravelAliasRepository {
  TravelAliasRepository({this.clientProvider});
  final SupabaseClient? Function()? clientProvider;
  static const _key = 'travel.aliases.v1';
  static const _pendingDoctors = 'travel.pending.doctors';
  static const _pendingLocations = 'travel.pending.locations';
  static const _pendingDoctorAliases = 'travel.pending.doctorAliases';
  Future<void> _queue = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  Future<AliasSnapshot> load({Iterable<CampVisit> visits = const []}) => _serialized(() => _load(visits: visits));

  Future<AliasSnapshot> _load({Iterable<CampVisit> visits = const []}) async {
    final local = await _local();
    final cloud = clientProvider?.call();
    final doctors = <String, DoctorRecord>{for (final d in local.doctors) d.id: d};
    final locations = <String, LocationAlias>{for (final a in local.locationAliases) locationKey(a.alias): a};
    final doctorAliases = <String, DoctorAlias>{for (final a in local.doctorAliases) doctorKey(a.alias): a};
    final tombstones = await _tombstones();
    final pending = await _pending();
    if (cloud != null) {
      try {
        final rows = await cloud.from('travel_doctors').select('id, name').timeout(const Duration(seconds: 5));
        for (final row in rows) {
          final doctor = DoctorRecord.fromJson(row);
          if (doctor != null && !pending.$1.contains(doctor.id)) doctors[doctor.id] = doctor;
        }
        final locationRows = await cloud.from('travel_location_aliases').select('alias, location, station_code, status').timeout(const Duration(seconds: 5));
        final cloudLocations = <String>{};
        for (final row in locationRows) {
          final alias = LocationAlias.fromJson({'alias': row['alias'], 'location': row['location'], 'stationCode': row['station_code'], 'status': row['status']});
          if (alias == null) continue;
          cloudLocations.add(locationKey(alias.alias));
          if (!tombstones.$1.contains(locationKey(alias.alias)) && !pending.$2.contains(locationKey(alias.alias))) locations[locationKey(alias.alias)] = alias;
        }
        final doctorRows = await cloud.from('travel_doctor_aliases').select('alias, doctor_id').timeout(const Duration(seconds: 5));
        final cloudDoctorAliases = <String>{};
        for (final row in doctorRows) {
          final alias = DoctorAlias.fromJson({'alias': row['alias'], 'doctorId': row['doctor_id']});
          if (alias == null) continue;
          cloudDoctorAliases.add(doctorKey(alias.alias));
          if (!tombstones.$2.contains(doctorKey(alias.alias)) && !pending.$3.contains(doctorKey(alias.alias))) doctorAliases[doctorKey(alias.alias)] = alias;
        }
        locations.removeWhere((key, _) => !cloudLocations.contains(key) && !pending.$2.contains(key));
        doctorAliases.removeWhere((key, _) => !cloudDoctorAliases.contains(key) && !pending.$3.contains(key));
        await _flush(cloud, locations.values, doctorAliases.values, doctors.values, tombstones, pending);
      } catch (_) { /* Local mappings remain authoritative offline. */ }
    }
    final merged = mergeDoctorRecords(doctors.values.toList(), visits);
    final snapshot = AliasSnapshot(doctors: merged, locationAliases: locations.values.toList(), doctorAliases: doctorAliases.values.toList());
    await _saveLocal(snapshot);
    return snapshot;
  }

  Future<void> saveDoctor(DoctorRecord doctor) => _serialized(() => _saveDoctor(doctor));

  Future<void> _saveDoctor(DoctorRecord doctor) async {
    if (doctor.id.trim().isEmpty || doctor.id.contains('|') || normalizeDoctorName(doctor.name).isEmpty) throw const FormatException('A valid doctor ID and name are required.');
    final local = await _local();
    final doctors = <String, DoctorRecord>{for (final d in local.doctors) d.id: d};
    doctors[doctor.id] = doctor;
    await _saveLocal(AliasSnapshot(doctors: doctors.values.toList(), locationAliases: local.locationAliases, doctorAliases: local.doctorAliases));
    await _markPending(_pendingDoctors, doctor.id, true);
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_doctors').upsert({'id': doctor.id, 'name': doctor.name, 'name_key': doctorKey(doctor.name)}).timeout(const Duration(seconds: 5)); await _markPending(_pendingDoctors, doctor.id, false); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> saveLocation(LocationAlias alias) => _serialized(() => _saveLocation(alias));

  Future<void> _saveLocation(LocationAlias alias) async {
    if (normalizeLocation(alias.alias).isEmpty || normalizeLocation(alias.location).isEmpty) throw const FormatException('A location alias and name are required.');
    if (alias.stationCode != null && stationByCode(alias.stationCode) == null) throw const FormatException('Only verified Kerala station codes can be saved.');
    if (alias.status == CampaignLocationStatus.verified && alias.stationCode == null || alias.status != CampaignLocationStatus.verified && alias.stationCode != null || alias.status == CampaignLocationStatus.excluded || isDubai(alias.alias) || isDubai(alias.location)) throw const FormatException('A verified alias needs a Kerala station code; Dubai is always excluded.');
    final local = await _local();
    final locations = <String, LocationAlias>{for (final a in local.locationAliases) locationKey(a.alias): a};
    locations[locationKey(alias.alias)] = alias;
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: locations.values.toList(), doctorAliases: local.doctorAliases));
    await _clearTombstone(true, locationKey(alias.alias));
    await _markPending(_pendingLocations, locationKey(alias.alias), true);
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_location_aliases').upsert({'alias_key': locationKey(alias.alias), 'alias': alias.alias,
        'location': alias.location, 'station_code': alias.stationCode, 'status': alias.status.name}).timeout(const Duration(seconds: 5)); await _markPending(_pendingLocations, locationKey(alias.alias), false); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> saveDoctorAlias(DoctorAlias alias) => _serialized(() => _saveDoctorAlias(alias));

  Future<void> _saveDoctorAlias(DoctorAlias alias) async {
    if (doctorKey(alias.alias).isEmpty) throw const FormatException('A doctor alias is required.');
    final local = await _local();
    if (!defaultDoctors.any((d) => d.id == alias.doctorId) && !local.doctors.any((d) => d.id == alias.doctorId)) throw const FormatException('Confirm a doctor record before saving its alias.');
    final aliases = <String, DoctorAlias>{for (final a in local.doctorAliases) doctorKey(a.alias): a};
    aliases[doctorKey(alias.alias)] = alias;
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases, doctorAliases: aliases.values.toList()));
    await _clearTombstone(false, doctorKey(alias.alias));
    await _markPending(_pendingDoctorAliases, doctorKey(alias.alias), true);
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_doctor_aliases').upsert({'alias_key': doctorKey(alias.alias), 'alias': alias.alias, 'doctor_id': alias.doctorId}).timeout(const Duration(seconds: 5)); await _markPending(_pendingDoctorAliases, doctorKey(alias.alias), false); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> removeLocation(String alias) => _serialized(() => _removeLocation(alias));

  Future<void> _removeLocation(String alias) async {
    final key = locationKey(alias);
    final local = await _local();
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases.where((a) => locationKey(a.alias) != key).toList(), doctorAliases: local.doctorAliases));
    await _markPending(_pendingLocations, key, false);
    await _addTombstone(true, key);
    final cloud = clientProvider?.call();
    if (cloud != null) { try { await cloud.from('travel_location_aliases').delete().eq('alias_key', key).timeout(const Duration(seconds: 5)); await _clearTombstone(true, key); } catch (_) { /* Retry on next load. */ } }
  }

  Future<void> removeDoctorAlias(String alias) => _serialized(() => _removeDoctorAlias(alias));

  Future<void> _removeDoctorAlias(String alias) async {
    final key = doctorKey(alias);
    final local = await _local();
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases, doctorAliases: local.doctorAliases.where((a) => doctorKey(a.alias) != key).toList()));
    await _markPending(_pendingDoctorAliases, key, false);
    await _addTombstone(false, key);
    final cloud = clientProvider?.call();
    if (cloud != null) { try { await cloud.from('travel_doctor_aliases').delete().eq('alias_key', key).timeout(const Duration(seconds: 5)); await _clearTombstone(false, key); } catch (_) { /* Retry on next load. */ } }
  }

  Future<AliasSnapshot> _local() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const AliasSnapshot();
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return AliasSnapshot(
        doctors: (data['doctors'] as List? ?? const []).map(DoctorRecord.fromJson).whereType<DoctorRecord>().toList(),
        locationAliases: (data['locationAliases'] as List? ?? const []).map(LocationAlias.fromJson).whereType<LocationAlias>().toList(),
        doctorAliases: (data['doctorAliases'] as List? ?? const []).map(DoctorAlias.fromJson).whereType<DoctorAlias>().toList(),
      );
    } catch (_) { return const AliasSnapshot(); }
  }

  Future<void> _saveLocal(AliasSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode({'doctors': snapshot.doctors.map((d) => d.toJson()).toList(),
      'locationAliases': snapshot.locationAliases.map((a) => a.toJson()).toList(), 'doctorAliases': snapshot.doctorAliases.map((a) => a.toJson()).toList()}));
  }

  Future<(Set<String>, Set<String>)> _tombstones() async {
    final prefs = await SharedPreferences.getInstance();
    return ((prefs.getStringList('travel.deleted.locations') ?? const []).toSet(), (prefs.getStringList('travel.deleted.doctors') ?? const []).toSet());
  }
  Future<void> _addTombstone(bool location, String key) async {
    final prefs = await SharedPreferences.getInstance();
    final name = location ? 'travel.deleted.locations' : 'travel.deleted.doctors';
    final values = (prefs.getStringList(name) ?? const []).toSet()..add(key);
    await prefs.setStringList(name, values.toList());
  }
  Future<void> _clearTombstone(bool location, String key) async {
    final prefs = await SharedPreferences.getInstance();
    final name = location ? 'travel.deleted.locations' : 'travel.deleted.doctors';
    final values = (prefs.getStringList(name) ?? const []).toSet()..remove(key);
    await prefs.setStringList(name, values.toList());
  }

  Future<(Set<String>, Set<String>, Set<String>)> _pending() async {
    final prefs = await SharedPreferences.getInstance();
    return ((prefs.getStringList(_pendingDoctors) ?? const []).toSet(), (prefs.getStringList(_pendingLocations) ?? const []).toSet(), (prefs.getStringList(_pendingDoctorAliases) ?? const []).toSet());
  }

  Future<void> _markPending(String name, String key, bool add) async {
    final prefs = await SharedPreferences.getInstance();
    final values = (prefs.getStringList(name) ?? const []).toSet();
    if (add) { values.add(key); } else { values.remove(key); }
    await prefs.setStringList(name, values.toList());
  }

  Future<void> _flush(SupabaseClient cloud, Iterable<LocationAlias> locations, Iterable<DoctorAlias> doctors, Iterable<DoctorRecord> records, (Set<String>, Set<String>) tombstones, (Set<String>, Set<String>, Set<String>) pending) async {
    for (final d in records.where((d) => pending.$1.contains(d.id))) {
      try { await cloud.from('travel_doctors').upsert({'id': d.id, 'name': d.name, 'name_key': doctorKey(d.name)}).timeout(const Duration(seconds: 5)); await _markPending(_pendingDoctors, d.id, false); } catch (_) { /* best effort */ }
    }
    for (final a in locations.where((a) => pending.$2.contains(locationKey(a.alias)))) {
      try { await cloud.from('travel_location_aliases').upsert({'alias_key': locationKey(a.alias), 'alias': a.alias, 'location': a.location, 'station_code': a.stationCode, 'status': a.status.name}).timeout(const Duration(seconds: 5)); await _markPending(_pendingLocations, locationKey(a.alias), false); } catch (_) { /* best effort */ }
    }
    for (final a in doctors.where((a) => pending.$3.contains(doctorKey(a.alias)))) {
      try { await cloud.from('travel_doctor_aliases').upsert({'alias_key': doctorKey(a.alias), 'alias': a.alias, 'doctor_id': a.doctorId}).timeout(const Duration(seconds: 5)); await _markPending(_pendingDoctorAliases, doctorKey(a.alias), false); } catch (_) { /* best effort */ }
    }
    for (final key in tombstones.$1) { try { await cloud.from('travel_location_aliases').delete().eq('alias_key', key).timeout(const Duration(seconds: 5)); await _clearTombstone(true, key); } catch (_) { /* best effort */ } }
    for (final key in tombstones.$2) { try { await cloud.from('travel_doctor_aliases').delete().eq('alias_key', key).timeout(const Duration(seconds: 5)); await _clearTombstone(false, key); } catch (_) { /* best effort */ } }
  }
}

class WorkspaceReviewCache implements AiReviewCache {
  WorkspaceReviewCache({required this.local, this.clientProvider});
  final AiReviewCache local;
  final SupabaseClient? Function()? clientProvider;
  @override
  Future<AiReview?> get(String key) async {
    try { final value = await local.get(key); if (value != null) return value; } catch (_) { /* Try shared cache. */ }
    final cloud = clientProvider?.call();
    if (cloud == null) return null;
    try {
      final row = await cloud.from('travel_ai_reviews').select('result').eq('fingerprint', key).maybeSingle().timeout(const Duration(seconds: 5));
      if (row == null) return null;
      final parsed = AiReview.parse(row['result']);
      await local.put(key, parsed);
      return parsed;
    } catch (_) { return null; }
  }
  @override
  Future<void> put(String key, AiReview review) async {
    try { await local.put(key, review); } catch (_) { /* Shared cache may still work. */ }
    final cloud = clientProvider?.call();
    if (cloud == null) return;
    try { await cloud.from('travel_ai_reviews').upsert({'fingerprint': key, 'result': review.toJson()}).timeout(const Duration(seconds: 5)); } catch (_) { /* Local cache remains available. */ }
  }
}
