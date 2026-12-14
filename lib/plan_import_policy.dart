import 'models.dart';
import 'route_planner.dart';
import 'storage.dart';
import 'travel_resolution.dart';

enum PlanImportMode { keepExisting, replaceAll }

class PlanImportConflict {
  const PlanImportConflict({
    required this.doctor,
    required this.date,
    required this.locations,
  });

  final String doctor;
  final DateTime date;
  final List<String> locations;
}

class PlanImportPreview {
  const PlanImportPreview({
    required this.visits,
    required this.addedCount,
    required this.duplicateCount,
    required this.conflicts,
    required this.reconciliation,
  });

  final List<CampVisit> visits;
  final int addedCount;
  final int duplicateCount;
  final List<PlanImportConflict> conflicts;
  final ReconcileResult reconciliation;
}

/// Builds a preview without mutating the existing visits, bookings or dates.
/// Keep mode gives existing visits precedence; replace mode uses only imports.
PlanImportPreview previewPlanImport({
  required List<CampVisit> existing,
  required List<CampVisit> incoming,
  required PlanImportMode mode,
  required Map<String, bool> booked,
  required Map<String, String> dateOverrides,
  LocationResolver locations = const LocationResolver(),
}) {
  final visits = <CampVisit>[
    if (mode == PlanImportMode.keepExisting) ...existing,
  ];
  var duplicates = 0;
  for (final visit in incoming) {
    if (visits.any((other) => other.sameVisit(visit))) {
      duplicates++;
      continue;
    }
    visits.add(visit);
  }

  final conflicts = _planConflicts(
    mode == PlanImportMode.keepExisting ? existing : const [],
    incoming,
    locations,
  );
  final reconciliation = reconcileState(
    newLegs: buildTicketLegs(visits, locations: locations),
    previousBooked: booked,
    previousDateOverrides: dateOverrides,
  );
  return PlanImportPreview(
    visits: visits,
    addedCount: mode == PlanImportMode.keepExisting
        ? visits.length - existing.length
        : visits.length,
    duplicateCount: duplicates,
    conflicts: conflicts,
    reconciliation: reconciliation,
  );
}

/// Imported aliases override matching local aliases, just as saving them does.
List<LocationAlias> mergePlanImportLocationAliases(
  List<LocationAlias> existing,
  List<LocationAlias> incoming,
) {
  final merged = <String, LocationAlias>{
    for (final alias in existing) locationKey(alias.alias): alias,
    for (final alias in incoming) locationKey(alias.alias): alias,
  };
  return merged.values.toList();
}

List<DoctorAlias> mergePlanImportDoctorAliases(
  List<DoctorAlias> existing,
  List<DoctorAlias> incoming,
) {
  final merged = <String, DoctorAlias>{
    for (final alias in existing) doctorKey(alias.alias): alias,
    for (final alias in incoming) doctorKey(alias.alias): alias,
  };
  return merged.values.toList();
}

String _doctorIdentity(CampVisit visit) =>
    visit.doctorId ?? visitDoctorIdentity(visit.doctor);

String _locationIdentity(CampVisit visit, LocationResolver locations) {
  if (!visit.isManualRoute) return 'station:${visit.city.station}';
  if (!visit.isCampaignRoute) {
    final place = visit.placeLabel;
    final resolved = locations.resolve(place);
    if (resolved.stationCode != null) return 'station:${resolved.stationCode}';
    return 'place:${locationKey(place)}';
  }
  final code = visit.stationCode;
  if (code != null && stationByCode(code) != null) {
    return 'station:${code.toUpperCase()}';
  }
  final raw = visit.originalLocation ?? visit.placeLabel;
  final resolved = locations.resolve(raw);
  if (resolved.stationCode != null) return 'station:${resolved.stationCode}';
  final place = locationKey(visit.placeLabel);
  return 'place:${place.isEmpty ? locationKey(raw) : place}';
}

String _locationLabel(CampVisit visit) {
  final place = visit.placeLabel.trim();
  return place.isEmpty ? (visit.originalLocation ?? 'Unknown location') : place;
}

List<PlanImportConflict> _planConflicts(
  List<CampVisit> existing,
  List<CampVisit> incoming,
  LocationResolver locations,
) {
  final groups = <String, List<CampVisit>>{};
  final incomingGroups = <String>{};
  for (final visit in existing) {
    final key = '${_doctorIdentity(visit)}|${visit.dateKey}';
    groups.putIfAbsent(key, () => []).add(visit);
  }
  for (final visit in incoming) {
    final key = '${_doctorIdentity(visit)}|${visit.dateKey}';
    incomingGroups.add(key);
    groups.putIfAbsent(key, () => []).add(visit);
  }
  final conflicts = <PlanImportConflict>[];
  for (final key in incomingGroups) {
    final visits = groups[key]!;
    final places = <String, String>{};
    for (final visit in visits) {
      final location = _locationIdentity(visit, locations);
      places.putIfAbsent(location, () => _locationLabel(visit));
    }
    if (places.length < 2) continue;
    final first = visits.first;
    conflicts.add(PlanImportConflict(
      doctor: first.doctor,
      date: dateOnly(first.date),
      locations: places.values.toSet().toList()..sort(),
    ));
  }
  conflicts.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.doctor.compareTo(b.doctor);
  });
  return conflicts;
}
