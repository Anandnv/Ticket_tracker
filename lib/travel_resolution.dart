import 'kerala_stations.dart';
import 'models.dart';

String locationKey(String value) => normalizeLocation(value)
    .toLowerCase()
    .replaceAll(RegExp(r'\bjn\.?\b'), 'junction')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

String doctorKey(String value) {
  final name = normalizeDoctorName(value).toLowerCase();
  final key = name.replaceAll(RegExp(r'[^a-z0-9]+'), '');
  return key.isEmpty ? name : key;
}

String legacyDoctorId(String name) => visitDoctorIdentity(name);

class DoctorRecord {
  const DoctorRecord({required this.id, required this.name});
  final String id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  static DoctorRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || id.isEmpty || name is! String || name.trim().isEmpty) return null;
    return DoctorRecord(id: id, name: normalizeDoctorName(name));
  }
}

const defaultDoctors = <DoctorRecord>[
  DoctorRecord(id: 'doctor:suhail', name: 'Suhail'),
  DoctorRecord(id: 'doctor:tahsin', name: 'Tahsin'),
  DoctorRecord(id: 'doctor:musafir', name: 'Musafir'),
  DoctorRecord(id: 'doctor:musthafa', name: 'Musthafa'),
];

class DoctorAlias {
  const DoctorAlias({required this.alias, required this.doctorId});
  final String alias;
  final String doctorId;
  Map<String, dynamic> toJson() => {'alias': alias, 'doctorId': doctorId};
  static DoctorAlias? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final alias = raw['alias'];
    final doctorId = raw['doctorId'];
    if (alias is! String || alias.trim().isEmpty || doctorId is! String || doctorId.isEmpty) return null;
    return DoctorAlias(alias: alias, doctorId: doctorId);
  }
}

class LocationAlias {
  const LocationAlias({required this.alias, required this.location, this.stationCode, this.status = CampaignLocationStatus.unknown});
  final String alias;
  final String location;
  final String? stationCode;
  final CampaignLocationStatus status;
  Map<String, dynamic> toJson() => {
    'alias': alias, 'location': location, 'stationCode': stationCode, 'status': status.name,
  };
  static LocationAlias? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final alias = raw['alias'];
    final location = raw['location'];
    final code = raw['stationCode'];
    if (alias is! String || alias.trim().isEmpty || location is! String || location.trim().isEmpty ||
        (code != null && code is! String)) {
      return null;
    }
    final status = CampaignLocationStatus.values.where((s) => s.name == raw['status']).firstOrNull ?? CampaignLocationStatus.unknown;
    return LocationAlias(alias: alias, location: location, stationCode: code as String?, status: status);
  }
}

class LocationResolution {
  const LocationResolution({
    required this.original, required this.location, required this.status,
    this.stationCode, this.candidates = const [], this.requiresReview = false,
    this.source = 'preserved',
  });
  final String original;
  final String location;
  final CampaignLocationStatus status;
  final String? stationCode;
  final List<String> candidates;
  final bool requiresReview;
  final String source;
  bool get excluded => status == CampaignLocationStatus.excluded;
  bool get unresolved => !excluded && (status == CampaignLocationStatus.unknown || requiresReview);
}

class DoctorResolution {
  const DoctorResolution({required this.original, this.doctor, this.candidates = const [], this.requiresReview = false, this.source = 'unmatched'});
  final String original;
  final DoctorRecord? doctor;
  final List<DoctorRecord> candidates;
  final bool requiresReview;
  final String source;
}

const _outsideLocations = <String>{
  'bengaluru', 'bangalore', 'chennai', 'madras', 'mumbai', 'bombay', 'delhi',
  'new delhi', 'hyderabad', 'coimbatore', 'mangalore', 'mangaluru', 'manglore',
  'mysuru', 'mysore', 'pune', 'kolkata', 'goa', 'ahmedabad', 'jaipur', 'lucknow',
  'chandigarh', 'nagpur', 'indore', 'bhopal', 'surat', 'patna', 'visakhapatnam',
  'vijayawada', 'tirupati', 'salem', 'madurai', 'erode', 'trichy', 'tiruchirappalli',
  'nagercoil', 'kanyakumari', 'ooty', 'udhagamandalam', 'mahe', 'abu dhabi', 'sharjah',
};

bool isDubai(String raw) => RegExp(r'(^|[^a-z])(?:dubai|dubayy|dxb)(?=$|[^a-z])').hasMatch(raw.toLowerCase());

KeralaStation? stationByCode(String? code) {
  if (code == null) return null;
  final upper = code.trim().toUpperCase();
  for (final station in keralaStations) {
    if (station.code == upper) return station;
  }
  return null;
}

class LocationResolver {
  const LocationResolver({this.aliases = const [], this.stations = keralaStations});
  final List<LocationAlias> aliases;
  final List<KeralaStation> stations;

  List<KeralaStation> _matches(String raw) {
    final key = locationKey(raw);
    if (key.isEmpty) return const [];
    final found = <String, KeralaStation>{};
    for (final station in stations) {
      if (key == station.code.toLowerCase() || key == locationKey(station.name) ||
          station.aliases.any((alias) => locationKey(alias) == key)) {
        found[station.code] = station;
      }
    }
    return found.values.toList()..sort((a, b) => a.code.compareTo(b.code));
  }

  List<KeralaStation> _ambiguous(String raw) {
    final key = locationKey(raw);
    for (final entry in ambiguousKeralaLocations.entries) {
      if (locationKey(entry.key) == key) {
        return entry.value.map((code) => stationByCode(code)).whereType<KeralaStation>().toList();
      }
    }
    return const [];
  }

  LocationResolution resolve(String raw, {String? suggestedLocation, String? suggestedStationCode, bool aiRequiresReview = true}) {
    final original = normalizeLocation(raw);
    if (original.isEmpty) {
      return const LocationResolution(original: '', location: '', status: CampaignLocationStatus.unknown, requiresReview: true, source: 'missing');
    }
    if (isDubai(original)) {
      return LocationResolution(original: original, location: original, status: CampaignLocationStatus.excluded, source: 'dubai');
    }
    final code = stationByCode(original);
    if (code != null) return _verified(original, code, 'station-code');
    final canonical = stations.where((s) => locationKey(s.name) == locationKey(original)).toList();
    if (canonical.length == 1) return _verified(original, canonical.single, 'station-name');
    final confirmed = aliases.where((a) => locationKey(a.alias) == locationKey(original)).toList();
    if (confirmed.isNotEmpty) {
      final targets = confirmed.map((a) => '${a.stationCode ?? ''}|${a.location}|${a.status.name}').toSet();
      if (targets.length > 1) {
        return LocationResolution(original: original, location: original, status: CampaignLocationStatus.unknown, requiresReview: true, candidates: confirmed.map((a) => a.stationCode).whereType<String>().toList(), source: 'conflicting-alias');
      }
      final alias = confirmed.first;
      final station = stationByCode(alias.stationCode);
      if (alias.stationCode != null && station == null) {
        return LocationResolution(original: original, location: original, status: CampaignLocationStatus.unknown, requiresReview: true, source: 'invalid-alias');
      }
      return LocationResolution(original: original, location: station?.name ?? alias.location, stationCode: station?.code, status: station != null ? CampaignLocationStatus.verified : alias.status, source: 'confirmed');
    }
    final exact = _matches(original);
    final ambiguous = _ambiguous(original);
    if (ambiguous.length > 1) {
      return LocationResolution(original: original, location: original, status: CampaignLocationStatus.unknown, candidates: ambiguous.map((s) => s.code).toList(), requiresReview: true, source: 'ambiguous');
    }
    if (exact.length == 1) return _verified(original, exact.single, 'station-name-or-alias');
    if (exact.length > 1) {
      return LocationResolution(original: original, location: original, status: CampaignLocationStatus.unknown, candidates: exact.map((s) => s.code).toList(), requiresReview: true, source: 'ambiguous');
    }
    if (_outsideLocations.contains(locationKey(original))) {
      return LocationResolution(original: original, location: original, status: CampaignLocationStatus.outside, source: 'outside');
    }
    final suggested = stationByCode(suggestedStationCode);
    final suggestedNameMatches = suggested != null && suggestedLocation != null &&
        (locationKey(suggestedLocation) == locationKey(suggested.name) || suggested.aliases.any((a) => locationKey(a) == locationKey(suggestedLocation)));
    if (suggested != null && (suggestedNameMatches || suggestedLocation == null) &&
        !aiRequiresReview && _uniqueCloseStation(original, suggested)) {
      return _verified(original, suggested, 'ai-verified');
    }
    return LocationResolution(
      original: original, location: original, status: CampaignLocationStatus.unknown,
      candidates: suggested == null ? const [] : [suggested.code], requiresReview: true,
      source: suggestedStationCode != null && suggested == null ? 'invalid-ai-station' : (suggested != null ? 'ai-suggestion' : 'unresolved'),
    );
  }

  bool _uniqueCloseStation(String raw, KeralaStation suggestion) {
    final key = locationKey(raw);
    final close = <String>{};
    for (final station in stations) {
      if ([station.name, ...station.aliases].any((name) => _close(key, locationKey(name)))) close.add(station.code);
    }
    return close.length == 1 && close.contains(suggestion.code);
  }

  LocationResolution _verified(String raw, KeralaStation station, String source) => LocationResolution(
    original: raw, location: station.name, stationCode: station.code,
    status: CampaignLocationStatus.verified, source: source,
  );
}

class DoctorResolver {
  const DoctorResolver({this.doctors = const [], this.aliases = const []});
  final List<DoctorRecord> doctors;
  final List<DoctorAlias> aliases;

  DoctorResolution resolve(String raw, {String? suggestedId}) {
    final original = normalizeLocation(raw);
    final key = doctorKey(original);
    if (key.isEmpty) return DoctorResolution(original: original, requiresReview: true, source: 'missing');
    final confirmed = aliases.where((a) => doctorKey(a.alias) == key).toList();
    final ids = confirmed.map((a) => a.doctorId).toSet();
    if (ids.length == 1) {
      final doctor = _byId(ids.single);
      if (doctor != null) return DoctorResolution(original: original, doctor: doctor, source: 'confirmed-alias');
    }
    if (ids.length > 1) {
      return DoctorResolution(original: original, candidates: ids.map(_byId).whereType<DoctorRecord>().toList(), requiresReview: true, source: 'conflicting-alias');
    }
    final exact = doctors.where((d) => doctorKey(d.name) == key).toList();
    if (exact.length == 1) return DoctorResolution(original: original, doctor: exact.single, source: 'exact');
    if (exact.length > 1) return DoctorResolution(original: original, candidates: exact, requiresReview: true, source: 'ambiguous');
    final candidates = <String, DoctorRecord>{};
    final ai = _byId(suggestedId);
    if (ai != null && _close(key, doctorKey(ai.name))) candidates[ai.id] = ai;
    for (final doctor in doctors) {
      final known = doctorKey(doctor.name);
      final abbreviation = key.length >= 3 && (known.startsWith(key) || (key.startsWith(known) && known.length >= 4));
      if (_close(key, known) || abbreviation) candidates[doctor.id] = doctor;
    }
    return DoctorResolution(original: original, candidates: candidates.values.toList(), requiresReview: true,
        source: suggestedId != null && (ai == null || !_close(key, doctorKey(ai.name))) ? 'invalid-ai-doctor' : (candidates.isEmpty ? 'unmatched' : 'suggestion'));
  }

  DoctorRecord? _byId(String? id) {
    if (id == null) return null;
    for (final doctor in doctors) {
      if (doctor.id == id) return doctor;
    }
    return null;
  }
}

bool _close(String a, String b) {
  if (a.isEmpty || b.isEmpty || a == b) return a == b && a.isNotEmpty;
  final max = a.length > b.length ? a.length : b.length;
  if (max < 4) return false;
  final threshold = max >= 7 ? 2 : 1;
  final previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0);
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      final aCost = current[j - 1] + 1;
      final bCost = previous[j] + 1;
      final cCost = previous[j - 1] + cost;
      current[j] = aCost < bCost ? (aCost < cCost ? aCost : cCost) : (bCost < cCost ? bCost : cCost);
    }
    for (var j = 0; j <= b.length; j++) { previous[j] = current[j]; }
  }
  return previous[b.length] <= threshold;
}

List<DoctorRecord> mergeDoctorRecords(List<DoctorRecord> existing, Iterable<CampVisit> visits) {
  final records = <String, DoctorRecord>{for (final d in defaultDoctors) d.id: d};
  for (final d in existing) { records[d.id] = d; }
  for (final visit in visits) {
    final name = normalizeDoctorName(visit.doctor);
    if (name.isEmpty) continue;
    final id = visit.doctorId ?? legacyDoctorId(name);
    records.putIfAbsent(id, () => DoctorRecord(id: id, name: name));
  }
  return records.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}
