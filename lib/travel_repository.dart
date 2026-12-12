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

  Future<AliasSnapshot> load({Iterable<CampVisit> visits = const []}) async {
    final local = await _local();
    final cloud = clientProvider?.call();
    final doctors = <String, DoctorRecord>{for (final d in local.doctors) d.id: d};
    final locations = <String, LocationAlias>{for (final a in local.locationAliases) locationKey(a.alias): a};
    final doctorAliases = <String, DoctorAlias>{for (final a in local.doctorAliases) doctorKey(a.alias): a};
    final tombstones = await _tombstones();
    if (cloud != null) {
      try {
        final rows = await cloud.from('travel_doctors').select('id, name');
        for (final row in rows) {
          final doctor = DoctorRecord.fromJson(row);
          if (doctor != null) doctors[doctor.id] = doctor;
        }
        final locationRows = await cloud.from('travel_location_aliases').select('alias, location, station_code, status');
        for (final row in locationRows) {
          final alias = LocationAlias.fromJson({'alias': row['alias'], 'location': row['location'], 'stationCode': row['station_code'], 'status': row['status']});
          if (alias != null && !tombstones.$1.contains(locationKey(alias.alias))) locations[locationKey(alias.alias)] = alias;
        }
        final doctorRows = await cloud.from('travel_doctor_aliases').select('alias, doctor_id');
        for (final row in doctorRows) {
          final alias = DoctorAlias.fromJson({'alias': row['alias'], 'doctorId': row['doctor_id']});
          if (alias != null && !tombstones.$2.contains(doctorKey(alias.alias))) doctorAliases[doctorKey(alias.alias)] = alias;
        }
        await _flush(cloud, locations.values, doctorAliases.values, doctors.values, tombstones);
      } catch (_) { /* Local mappings remain authoritative offline. */ }
    }
    final merged = mergeDoctorRecords(doctors.values.toList(), visits);
    final snapshot = AliasSnapshot(doctors: merged, locationAliases: locations.values.toList(), doctorAliases: doctorAliases.values.toList());
    await _saveLocal(snapshot);
    return snapshot;
  }

  Future<void> saveDoctor(DoctorRecord doctor) async {
    final local = await _local();
    final doctors = <String, DoctorRecord>{for (final d in local.doctors) d.id: d};
    doctors[doctor.id] = doctor;
    await _saveLocal(AliasSnapshot(doctors: doctors.values.toList(), locationAliases: local.locationAliases, doctorAliases: local.doctorAliases));
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_doctors').upsert({'id': doctor.id, 'name': doctor.name, 'name_key': doctorKey(doctor.name)}); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> saveLocation(LocationAlias alias) async {
    if (alias.stationCode != null && stationByCode(alias.stationCode) == null) throw const FormatException('Only verified Kerala station codes can be saved.');
    final local = await _local();
    final locations = <String, LocationAlias>{for (final a in local.locationAliases) locationKey(a.alias): a};
    locations[locationKey(alias.alias)] = alias;
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: locations.values.toList(), doctorAliases: local.doctorAliases));
    await _clearTombstone(true, locationKey(alias.alias));
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_location_aliases').upsert({'alias_key': locationKey(alias.alias), 'alias': alias.alias,
        'location': alias.location, 'station_code': alias.stationCode, 'status': alias.status.name}); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> saveDoctorAlias(DoctorAlias alias) async {
    final local = await _local();
    final aliases = <String, DoctorAlias>{for (final a in local.doctorAliases) doctorKey(a.alias): a};
    aliases[doctorKey(alias.alias)] = alias;
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases, doctorAliases: aliases.values.toList()));
    await _clearTombstone(false, doctorKey(alias.alias));
    final cloud = clientProvider?.call();
    if (cloud != null) {
      try { await cloud.from('travel_doctor_aliases').upsert({'alias_key': doctorKey(alias.alias), 'alias': alias.alias, 'doctor_id': alias.doctorId}); } catch (_) { /* Saved locally; retry on next load. */ }
    }
  }

  Future<void> removeLocation(String alias) async {
    final key = locationKey(alias);
    final local = await _local();
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases.where((a) => locationKey(a.alias) != key).toList(), doctorAliases: local.doctorAliases));
    await _addTombstone(true, key);
    final cloud = clientProvider?.call();
    if (cloud != null) { try { await cloud.from('travel_location_aliases').delete().eq('alias_key', key); await _clearTombstone(true, key); } catch (_) { /* Retry on next load. */ } }
  }

  Future<void> removeDoctorAlias(String alias) async {
    final key = doctorKey(alias);
    final local = await _local();
    await _saveLocal(AliasSnapshot(doctors: local.doctors, locationAliases: local.locationAliases, doctorAliases: local.doctorAliases.where((a) => doctorKey(a.alias) != key).toList()));
    await _addTombstone(false, key);
    final cloud = clientProvider?.call();
    if (cloud != null) { try { await cloud.from('travel_doctor_aliases').delete().eq('alias_key', key); await _clearTombstone(false, key); } catch (_) { /* Retry on next load. */ } }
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

  Future<void> _flush(SupabaseClient cloud, Iterable<LocationAlias> locations, Iterable<DoctorAlias> doctors, Iterable<DoctorRecord> records, (Set<String>, Set<String>) tombstones) async {
    for (final d in records) {
      try { await cloud.from('travel_doctors').upsert({'id': d.id, 'name': d.name, 'name_key': doctorKey(d.name)}); } catch (_) { /* best effort */ }
    }
    for (final a in locations) {
      try { await cloud.from('travel_location_aliases').upsert({'alias_key': locationKey(a.alias), 'alias': a.alias, 'location': a.location, 'station_code': a.stationCode, 'status': a.status.name}); } catch (_) { /* best effort */ }
    }
    for (final a in doctors) {
      try { await cloud.from('travel_doctor_aliases').upsert({'alias_key': doctorKey(a.alias), 'alias': a.alias, 'doctor_id': a.doctorId}); } catch (_) { /* best effort */ }
    }
    for (final key in tombstones.$1) { try { await cloud.from('travel_location_aliases').delete().eq('alias_key', key); await _clearTombstone(true, key); } catch (_) { /* best effort */ } }
    for (final key in tombstones.$2) { try { await cloud.from('travel_doctor_aliases').delete().eq('alias_key', key); await _clearTombstone(false, key); } catch (_) { /* best effort */ } }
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
      final row = await cloud.from('travel_ai_reviews').select('result').eq('fingerprint', key).maybeSingle();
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
    try { await cloud.from('travel_ai_reviews').upsert({'fingerprint': key, 'result': review.toJson()}); } catch (_) { /* Local cache remains available. */ }
  }
}
