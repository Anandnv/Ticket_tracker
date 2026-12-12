import 'models.dart';
import 'travel_engine.dart';
import 'travel_resolution.dart';

enum ValidationSeverity { warning, error }
enum ValidationStatus { green, yellow, red }

class ValidationIssue {
  const ValidationIssue({required this.type, required this.message, this.severity = ValidationSeverity.error,
    this.doctorId, this.date, this.correctable = false});
  final String type;
  final String message;
  final ValidationSeverity severity;
  final String? doctorId;
  final String? date;
  final bool correctable;
  Map<String, dynamic> toJson() => {'type': type, 'message': message, 'severity': severity.name,
    if (doctorId != null) 'doctorId': doctorId, if (date != null) 'date': date, 'correctable': correctable};
}

class TravelValidation {
  const TravelValidation({required this.issues, required this.campaignsIncluded, required this.doctors,
    required this.travelEntries, required this.missingJourneys, required this.duplicateJourneys,
    required this.schedulingConflicts, required this.unresolvedLocations});
  final List<ValidationIssue> issues;
  final int campaignsIncluded;
  final int doctors;
  final int travelEntries;
  final int missingJourneys;
  final int duplicateJourneys;
  final int schedulingConflicts;
  final int unresolvedLocations;
  bool get hasErrors => issues.any((i) => i.severity == ValidationSeverity.error);
  bool get hasWarnings => issues.any((i) => i.severity == ValidationSeverity.warning);
  bool get passed => !hasErrors && !hasWarnings;
  bool get structuralPassed => !hasErrors;
  ValidationStatus get status => hasErrors ? ValidationStatus.red : (hasWarnings ? ValidationStatus.yellow : ValidationStatus.green);
  String get label => hasErrors ? 'FAILED' : (hasWarnings ? 'REVIEW REQUIRED' : 'PASSED');
  Map<String, dynamic> toJson() => {'status': label, 'passed': passed, 'campaignsIncluded': campaignsIncluded,
    'doctors': doctors, 'travelEntries': travelEntries, 'missingJourneys': missingJourneys,
    'duplicateJourneys': duplicateJourneys, 'schedulingConflicts': schedulingConflicts,
    'unresolvedLocations': unresolvedLocations, 'issues': issues.map((i) => i.toJson()).toList()};
}

class _Expected {
  const _Expected(this.id, this.doctor, this.from, this.to, this.date, this.campDate, this.kind, this.campaignIds, this.manual);
  final String id;
  final String doctor;
  final String from;
  final String to;
  final DateTime date;
  final DateTime campDate;
  final String kind;
  final List<String> campaignIds;
  final bool manual;
}

int calendarDays(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

class TravelValidator {
  const TravelValidator();

  TravelValidation validate(TravelPlan plan, {Map<String, String> dateOverrides = const {}}) {
    final issues = <ValidationIssue>[];
    final campaigns = plan.campaigns;
    final journeys = plan.journeys;
    final byDoctor = <String, List<TravelCampaign>>{};
    final campaignById = <String, TravelCampaign>{};
    final campaignIds = <String>{};
    for (final campaign in campaigns) {
      if (campaign.excluded || isDubai(campaign.originalLocation)) {
        issues.add(ValidationIssue(type: 'dubai', message: 'Dubai must be excluded from all travel.', doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
      if (!campaignIds.add(campaign.id)) {
        issues.add(ValidationIssue(type: 'duplicate_campaign', message: 'Duplicate campaign assignment.', doctorId: campaign.doctorId, date: dateKey(campaign.date), correctable: true));
      }
      campaignById[campaign.id] = campaign;
      byDoctor.putIfAbsent(campaign.doctorId, () => []).add(campaign);
      if (campaign.unresolved) {
        issues.add(ValidationIssue(type: 'unresolved_location', message: 'Location "${campaign.originalLocation}" has no verified station mapping; the original name is preserved.', severity: ValidationSeverity.warning, doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
      if (campaign.status == CampaignLocationStatus.verified && (campaign.stationCode == null || stationByCode(campaign.stationCode) == null)) {
        issues.add(ValidationIssue(type: 'station_code', message: 'A verified Kerala station code is missing or invalid.', doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
      final originalCode = campaign.source?.stationCode;
      if (originalCode != null && stationByCode(originalCode) == null) {
        issues.add(ValidationIssue(type: 'station_code', message: 'An unverified station code was ignored; the original location is preserved.', severity: campaign.source?.locationStatus == CampaignLocationStatus.verified ? ValidationSeverity.error : ValidationSeverity.warning, doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
      if (campaign.manual && (campaign.from == null || campaign.from!.isEmpty || campaign.location.isEmpty || campaign.from!.toUpperCase() == campaign.location.toUpperCase())) {
        issues.add(ValidationIssue(type: 'manual_route', message: 'A manual route needs different From and To locations.', doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
    }
    for (final campaign in plan.excluded) {
      if (!isDubai(campaign.originalLocation)) {
        issues.add(ValidationIssue(type: 'excluded_location', message: 'Only Dubai may be excluded by location.', doctorId: campaign.doctorId, date: dateKey(campaign.date)));
      }
    }

    final expected = <String, _Expected>{};
    var conflicts = 0;
    for (final entry in byDoctor.entries) {
      final list = [...entry.value]..sort((a, b) {
        final date = a.date.compareTo(b.date);
        return date != 0 ? date : a.id.compareTo(b.id);
      });
      final perDay = <String, List<TravelCampaign>>{};
      for (final campaign in list) { perDay.putIfAbsent(dateKey(campaign.date), () => []).add(campaign); }
      for (final day in perDay.entries) {
        final locations = day.value.where((c) => !c.manual).map((c) => c.locationIdentity).toSet();
        if (locations.length > 1) {
          conflicts++;
          issues.add(ValidationIssue(type: 'scheduling_conflict', message: 'Doctor has conflicting campaign locations on ${day.key}.', doctorId: entry.key, date: day.key));
        }
      }
      for (final e in _expect(list)) { expected[e.id] = e; }
    }

    final actual = <String, TravelJourney>{};
    final physical = <String, TravelJourney>{};
    var duplicates = 0;
    for (final journey in journeys) {
      if (actual.containsKey(journey.id)) {
        duplicates++;
        issues.add(ValidationIssue(type: 'duplicate_journey', message: 'Duplicate journey ID: ${journey.id}.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
      } else { actual[journey.id] = journey; }
      final physicalKey = '${journey.doctorId}|${dateKey(journey.date)}|${journey.from.toUpperCase()}|${journey.to.toUpperCase()}|${journey.manual}';
      if (physical.containsKey(physicalKey) && physical[physicalKey]!.id != journey.id) {
        duplicates++;
        issues.add(ValidationIssue(type: 'duplicate_journey', message: 'Duplicate physical journey for the same doctor and date.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
      } else { physical[physicalKey] = journey; }
      if (!byDoctor.containsKey(journey.doctorId)) {
        issues.add(ValidationIssue(type: 'doctor_mismatch', message: 'Journey includes a doctor without a campaign assignment.', doctorId: journey.doctorId, date: dateKey(journey.date)));
      }
      for (final id in journey.campaignIds) {
        final campaign = campaignById[id];
        if (campaign == null || campaign.doctorId != journey.doctorId) {
          issues.add(ValidationIssue(type: 'doctor_mismatch', message: 'Journey references another doctor’s campaign.', doctorId: journey.doctorId, date: dateKey(journey.date)));
        }
      }
      if (journey.weekday != null && journey.weekday != journey.computedWeekday) {
        issues.add(ValidationIssue(type: 'weekday', message: 'Incorrect weekday for ${dateKey(journey.date)}.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
      }
      if (journey.fromCode != null && stationByCode(journey.fromCode) == null || journey.toCode != null && stationByCode(journey.toCode) == null) {
        issues.add(ValidationIssue(type: 'station_code', message: 'An unverified railway station code was used.', doctorId: journey.doctorId, date: dateKey(journey.date)));
      }
      if (isDubai(journey.from) || isDubai(journey.to)) {
        issues.add(ValidationIssue(type: 'dubai', message: 'Dubai must not appear in a journey.', doctorId: journey.doctorId, date: dateKey(journey.date)));
      }
    }

    var missing = 0;
    for (final e in expected.values) {
      final journey = actual[e.id];
      if (journey == null) {
        missing++;
        issues.add(ValidationIssue(type: e.kind == 'Return to Tirur' || e.kind == 'Return trip' ? 'missing_return' : 'missing_journey',
            message: 'Missing ${e.kind.toLowerCase()}: ${e.from} → ${e.to}.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
        continue;
      }
      if (journey.doctorId != e.doctor || journey.from != e.from || journey.to != e.to || journey.kind != e.kind) {
        issues.add(ValidationIssue(type: 'direction_or_doctor', message: 'Journey direction, type or doctor differs from the approved route.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
      }
      if (journey.campaignIds.toSet().length != e.campaignIds.toSet().length || !journey.campaignIds.toSet().containsAll(e.campaignIds)) {
        issues.add(ValidationIssue(type: 'campaign_coverage', message: 'Journey does not cover the correct campaign assignments.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
      }
      if (dateKey(journey.suggestedDate) != dateKey(e.date)) {
        issues.add(ValidationIssue(type: 'suggested_date', message: 'Suggested travel date does not match the campaign requirement.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
      }
      if (dateKey(journey.date) != dateKey(e.date) && !dateOverrides.containsKey(journey.id)) {
        issues.add(ValidationIssue(type: 'travel_date', message: 'Travel date differs from the approved campaign requirement without an override.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
      }
      if (dateOverrides.containsKey(journey.id)) {
        final parsed = parseCalendarDate(dateOverrides[journey.id]!);
        if (parsed == null || dateKey(journey.date) != dateKey(parsed)) {
          issues.add(ValidationIssue(type: 'travel_date', message: 'Confirmed travel-date override is not applied.', doctorId: e.doctor, date: dateKey(e.date), correctable: true));
        } else if (!_validOverride(journey)) {
          conflicts++;
          issues.add(ValidationIssue(type: 'scheduling_conflict', message: 'Travel-date override conflicts with the campaign date.', doctorId: e.doctor, date: dateKey(journey.date)));
        }
      }
    }
    for (final journey in journeys) {
      if (!expected.containsKey(journey.id)) {
        final unnecessary = journey.kind == 'Return to Tirur' && _hasNextConnected(journey, campaigns);
        issues.add(ValidationIssue(type: unnecessary ? 'unnecessary_return' : 'unexpected_journey', message: unnecessary ? 'Unnecessary return between connected campaigns.' : 'Journey is not required by the confirmed campaigns.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
      }
      if (journey.kind == 'Between camps') {
        final ids = journey.campaignIds.map((id) => campaignById[id]).whereType<TravelCampaign>().toList();
        if (ids.length != 2 || calendarDays(ids[0].date, ids[1].date) != 1) {
          issues.add(ValidationIssue(type: 'connection_date', message: 'Connected campaigns must be exactly one calendar day apart.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
        }
      }
      for (final id in journey.campaignIds) {
        final campaign = campaignById[id];
        if (campaign != null && (campaign.status == CampaignLocationStatus.outside || campaign.status == CampaignLocationStatus.unknown) && !campaign.manual &&
            journey.to != homeStation && journey.to != campaign.originalLocation && journey.from != campaign.originalLocation) {
          issues.add(ValidationIssue(type: 'preserve_location', message: 'Outside or unknown campaign location was not preserved.', doctorId: journey.doctorId, date: dateKey(journey.date), correctable: true));
        }
      }
    }

    for (var i = 1; i < journeys.length; i++) {
      if (journeys[i].date.isBefore(journeys[i - 1].date)) {
        issues.add(ValidationIssue(type: 'chronology', message: 'Travel journeys are not chronologically ordered.', correctable: true));
        break;
      }
    }
    for (var i = 1; i < plan.groups.length; i++) {
      if (plan.groups[i].date.isBefore(plan.groups[i - 1].date)) {
        issues.add(const ValidationIssue(type: 'chronology', message: 'Grouped journeys are not chronologically ordered.', correctable: true));
        break;
      }
    }
    _validateGroups(plan, issues);
    for (final campaign in campaigns) {
      if (campaign.manual || campaign.routeLabel == homeStation) continue;
      if (!journeys.any((j) => j.campaignIds.contains(campaign.id) && j.doctorId == campaign.doctorId)) {
        issues.add(ValidationIssue(type: 'campaign_coverage', message: 'Campaign assignment is not covered by any journey.', doctorId: campaign.doctorId, date: dateKey(campaign.date), correctable: true));
      }
    }
    return TravelValidation(issues: issues, campaignsIncluded: plan.campaignCount, doctors: byDoctor.length,
        travelEntries: plan.groups.length, missingJourneys: missing, duplicateJourneys: duplicates,
        schedulingConflicts: conflicts, unresolvedLocations: plan.unresolvedLocations);
  }

  List<_Expected> _expect(List<TravelCampaign> campaigns) {
    final result = <_Expected>[];
    final automatic = <TravelCampaign>[];
    for (final c in campaigns) {
      if (!c.manual) { automatic.add(c); continue; }
      final from = c.from ?? '';
      final to = c.location;
      if (from.isEmpty || to.isEmpty || from.toUpperCase() == to.toUpperCase()) continue;
      final key = travelDoctorKey(c.doctorId, c.doctorName);
      result.add(_Expected(manualTravelLegId(key, from, to, c.date, 'out'), c.doctorId, from, to, c.date, c.date, 'To visit', [c.id], true));
      if (c.includeReturn) result.add(_Expected(manualTravelLegId(key, from, to, c.date, 'back'), c.doctorId, to, from, c.date, c.date, 'Return trip', [c.id], true));
    }
    var trip = <TravelCampaign>[];
    void close() {
      if (trip.isEmpty) return;
      var current = homeStation;
      TravelCampaign? previous;
      for (final c in trip) {
        if (current != c.routeLabel) {
          final key = travelDoctorKey(c.doctorId, c.doctorName);
          final kind = current == homeStation ? 'To camp' : 'Between camps';
          result.add(_Expected(travelLegId(key, current, c.routeLabel, c.date), c.doctorId, current, c.routeLabel,
              previous == null ? c.date : previous.date, c.date, kind,
              previous == null ? [c.id] : [previous.id, c.id], false));
          current = c.routeLabel;
        }
        previous = c;
      }
      if (current != homeStation && previous != null) {
        final key = travelDoctorKey(previous.doctorId, previous.doctorName);
        result.add(_Expected(travelLegId(key, current, homeStation, previous.date), previous.doctorId, current, homeStation,
            previous.date, previous.date, 'Return to Tirur', [previous.id], false));
      }
      trip = [];
    }
    for (final c in automatic) {
      if (trip.isNotEmpty) {
        final previous = trip.last;
        final gap = calendarDays(previous.date, c.date);
        final conflict = gap == 0 && previous.locationIdentity != c.locationIdentity;
        if (gap > 1 || !previous.verified || !c.verified || conflict) close();
      }
      trip.add(c);
    }
    close();
    return result;
  }

  bool _validOverride(TravelJourney j) {
    if (j.kind == 'To camp' || j.kind == 'To visit') return !j.date.isAfter(j.campDate);
    if (j.kind == 'Return to Tirur' || j.kind == 'Return trip') return !j.date.isBefore(j.campDate);
    if (j.kind == 'Between camps') return !j.date.isBefore(j.suggestedDate) && !j.date.isAfter(j.campDate);
    return true;
  }

  bool _hasNextConnected(TravelJourney journey, List<TravelCampaign> campaigns) {
    final own = campaigns.where((c) => c.doctorId == journey.doctorId && c.verified && c.date.isAfter(journey.campDate)).toList()..sort((a, b) => a.date.compareTo(b.date));
    return own.isNotEmpty && calendarDays(journey.campDate, own.first.date) == 1;
  }

  void _validateGroups(TravelPlan plan, List<ValidationIssue> issues) {
    final journeys = {for (final j in plan.journeys) j.id: j};
    final seen = <String>{};
    for (final group in plan.groups) {
      final members = group.journeyIds.map((id) => journeys[id]).whereType<TravelJourney>().toList();
      if (members.length != group.journeyIds.length) {
        issues.add(ValidationIssue(type: 'grouping', message: 'Grouped journey references an unknown travel entry.', correctable: true));
      }
      final doctors = members.map((j) => j.doctorId).toSet();
      if (doctors.length != group.doctorIds.toSet().length || !doctors.containsAll(group.doctorIds) || group.doctorIds.toSet().length != group.doctorIds.length) {
        issues.add(ValidationIssue(type: 'grouping', message: 'Grouped doctor list does not match individual journeys.', correctable: true));
      }
      for (final id in group.journeyIds) {
        if (!seen.add(id)) issues.add(ValidationIssue(type: 'grouping', message: 'A journey appears in more than one group.', correctable: true));
      }
      if (group.roundTrip) {
        if (group.from != homeStation || group.to != 'TVC' || group.returnDate == null) {
          issues.add(ValidationIssue(type: 'grouping', message: 'A combined round trip must be TIR ↔ TVC.', correctable: true));
        }
        for (final doctor in group.doctorIds) {
          final own = members.where((j) => j.doctorId == doctor).toList();
          if (own.length != 2 || !own.any((j) => j.from == homeStation && j.to == 'TVC') || !own.any((j) => j.from == 'TVC' && j.to == homeStation)) {
            issues.add(ValidationIssue(type: 'grouping', message: 'A doctor in a combined round trip is missing an outbound or return journey.', doctorId: doctor, correctable: true));
          }
        }
      } else {
        for (final j in members) {
          if (j.from.toUpperCase() != group.from.toUpperCase() || j.to.toUpperCase() != group.to.toUpperCase() || dateKey(j.date) != dateKey(group.date)) {
            issues.add(ValidationIssue(type: 'grouping', message: 'A group contains different routes or dates.', correctable: true));
          }
        }
      }
    }
    if (seen.length != plan.journeys.length) {
      issues.add(const ValidationIssue(type: 'grouping', message: 'A journey is missing from the grouped list.', correctable: true));
    }
  }
}

class CorrectionResult {
  const CorrectionResult({required this.plan, required this.validation, required this.corrections});
  final TravelPlan plan;
  final TravelValidation validation;
  final int corrections;
}

CorrectionResult applyVerifiedCorrections(List<CampVisit> visits, TravelPlan current, {Map<String, String> dateOverrides = const {}, TravelEngine engine = const TravelEngine()}) {
  final validator = const TravelValidator();
  final before = validator.validate(current, dateOverrides: dateOverrides);
  final regenerated = engine.generate(visits, dateOverrides: dateOverrides);
  final after = validator.validate(regenerated, dateOverrides: dateOverrides);
  final remaining = after.issues.where((i) => i.correctable).length;
  final possible = before.issues.where((i) => i.correctable).length;
  return CorrectionResult(plan: regenerated, validation: after, corrections: possible > remaining ? possible - remaining : 0);
}
