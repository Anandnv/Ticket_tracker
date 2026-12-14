import 'models.dart';
import 'travel_resolution.dart';

const routingVersion = 'hybrid-routing-v1';
const homeStation = 'TIR';

String travelDoctorKey(String id, String name) => id == legacyDoctorId(name) ? name : id;

String travelLegId(String doctor, String from, String to, DateTime campDate) =>
    '$doctor|$from-$to|${dateKey(campDate)}';

String manualTravelLegId(String doctor, String from, String to, DateTime date, String direction) =>
    '$doctor|manual:${Uri.encodeComponent(normalizeLocation(from).toUpperCase())}>'
    '${Uri.encodeComponent(normalizeLocation(to).toUpperCase())}:$direction|${dateKey(date)}';

class TravelCampaign {
  const TravelCampaign({
    required this.id, required this.doctorId, required this.doctorName, required this.date,
    required this.location, required this.originalLocation, required this.status,
    this.stationCode, this.manual = false, this.from, this.includeReturn = false,
    this.confirmed = false, this.source,
  });
  final String id;
  final String doctorId;
  final String doctorName;
  final DateTime date;
  final String location;
  final String originalLocation;
  final CampaignLocationStatus status;
  final String? stationCode;
  final bool manual;
  final String? from;
  final bool includeReturn;
  final bool confirmed;
  final CampVisit? source;

  bool get excluded => status == CampaignLocationStatus.excluded;
  bool get verified => status == CampaignLocationStatus.verified && stationCode != null;
  bool get unresolved => !excluded && !manual && status == CampaignLocationStatus.unknown;
  String get routeLabel => verified ? stationCode! : location;
  String get locationIdentity => stationCode ?? locationKey(location);
  Map<String, dynamic> toJson() => {
    'id': id, 'doctorId': doctorId, 'date': dateKey(date), 'location': location,
    'originalLocation': originalLocation, 'stationCode': stationCode, 'status': status.name,
    'manual': manual, if (manual) 'from': from, if (manual) 'includeReturn': includeReturn,
    'confirmed': confirmed,
  };
}

class TravelJourney {
  const TravelJourney({
    required this.id, required this.doctorId, required this.doctorName, required this.from,
    required this.to, required this.date, required this.suggestedDate, required this.campDate,
    required this.kind, required this.campaignIds, this.fromCode, this.toCode,
    this.manual = false, this.roundTripKey, this.campCity = CampCity.custom,
    this.campPlace, this.sequence = 0, this.weekday,
  });
  final String id;
  final String doctorId;
  final String doctorName;
  final String from;
  final String to;
  final DateTime date;
  final DateTime suggestedDate;
  final DateTime campDate;
  final String kind;
  final List<String> campaignIds;
  final String? fromCode;
  final String? toCode;
  final bool manual;
  final String? roundTripKey;
  final CampCity campCity;
  final String? campPlace;
  final int sequence;
  final String? weekday;

  String get dateLabel => dateKey(date);
  String get computedWeekday => const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][date.weekday - 1];
  Map<String, dynamic> toJson() => {
    'id': id, 'doctorId': doctorId, 'from': from, 'to': to, 'date': dateKey(date),
    'weekday': computedWeekday, 'kind': kind, 'campaignIds': campaignIds,
    if (fromCode != null) 'fromCode': fromCode, if (toCode != null) 'toCode': toCode,
    if (manual) 'manual': true, if (roundTripKey != null) 'roundTripKey': roundTripKey,
  };

  TravelJourney withDate(DateTime value) => TravelJourney(
    id: id, doctorId: doctorId, doctorName: doctorName, from: from, to: to, date: value,
    suggestedDate: suggestedDate, campDate: campDate, kind: kind, campaignIds: campaignIds,
    fromCode: fromCode, toCode: toCode, manual: manual, roundTripKey: roundTripKey,
    campCity: campCity, campPlace: campPlace, sequence: sequence, weekday: weekday,
  );

  TravelJourney withSequence(int value) => TravelJourney(
    id: id, doctorId: doctorId, doctorName: doctorName, from: from, to: to, date: date,
    suggestedDate: suggestedDate, campDate: campDate, kind: kind, campaignIds: campaignIds,
    fromCode: fromCode, toCode: toCode, manual: manual, roundTripKey: roundTripKey,
    campCity: campCity, campPlace: campPlace, sequence: value, weekday: weekday,
  );

  TicketLeg toTicketLeg() => TicketLeg(
    id: id, doctor: doctorName, from: from, to: to, suggestedDate: suggestedDate,
    campCity: campCity, campDate: campDate, kind: kind, customCampPlace: campPlace,
  );
}

class TravelGroup {
  const TravelGroup({required this.id, required this.from, required this.to, required this.date,
    required this.doctorIds, required this.journeyIds, required this.kind, this.returnDate,
    this.roundTrip = false, this.sequence = 0});
  final String id;
  final String from;
  final String to;
  final DateTime date;
  final List<String> doctorIds;
  final List<String> journeyIds;
  final String kind;
  final DateTime? returnDate;
  final bool roundTrip;
  final int sequence;
  String get weekday => const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][date.weekday - 1];
  Map<String, dynamic> toJson() => {
    'id': id, 'from': from, 'to': to, 'date': dateKey(date), 'weekday': weekday,
    'doctorIds': doctorIds, 'journeyIds': journeyIds, 'kind': kind, 'roundTrip': roundTrip,
    if (returnDate != null) 'returnDate': dateKey(returnDate!),
  };
}

class TravelPlan {
  const TravelPlan({required this.campaigns, required this.excluded, required this.journeys, required this.groups});
  final List<TravelCampaign> campaigns;
  final List<TravelCampaign> excluded;
  final List<TravelJourney> journeys;
  final List<TravelGroup> groups;
  List<String> get doctorIds => campaigns.map((c) => c.doctorId).toSet().toList()..sort();
  int get campaignCount => campaigns.map((c) => '${dateKey(c.date)}|${c.locationIdentity}|${c.manual ? c.from ?? '' : ''}').toSet().length;
  int get unresolvedLocations => campaigns.where((c) => c.unresolved).map((c) => locationKey(c.originalLocation)).toSet().length;

  TravelPlan copyWith({List<TravelCampaign>? campaigns, List<TravelCampaign>? excluded, List<TravelJourney>? journeys, List<TravelGroup>? groups}) => TravelPlan(
    campaigns: campaigns ?? this.campaigns, excluded: excluded ?? this.excluded,
    journeys: journeys ?? this.journeys, groups: groups ?? this.groups,
  );
}

class TravelEngine {
  const TravelEngine({this.locations = const LocationResolver()});
  final LocationResolver locations;

  TravelPlan generate(List<CampVisit> visits, {Map<String, String> dateOverrides = const {}}) {
    final campaigns = <TravelCampaign>[];
    final excluded = <TravelCampaign>[];
    final seen = <String>{};
    final explicitCodes = <String, Set<String>>{};
    for (final visit in visits) {
      if (!visit.isCampaignRoute || visit.originalLocation == null || stationByCode(visit.stationCode) == null) continue;
      final key = '${visit.doctorId ?? legacyDoctorId(visit.doctor)}|${visit.dateKey}|${locationKey(visit.originalLocation!)}';
      explicitCodes.putIfAbsent(key, () => {}).add(visit.stationCode!.toUpperCase());
    }
    final unique = <String, CampVisit>{};
    for (final visit in visits) {
      final doctor = visit.doctorId ?? legacyDoctorId(visit.doctor);
      final raw = visit.originalLocation ?? visit.placeLabel;
      var key = '$doctor|${visit.dateKey}|${visit.isManualRoute ? 'manual' : visit.city.station}|${locationKey(raw)}';
      if (visit.isCampaignRoute && visit.originalLocation != null) {
        final base = '$doctor|${visit.dateKey}|${locationKey(visit.originalLocation!)}';
        if ((explicitCodes[base]?.length ?? 0) > 1 && stationByCode(visit.stationCode) != null) key = '$key|${visit.stationCode!.toUpperCase()}';
      }
      if (visit.isManualRoute && !visit.isCampaignRoute) key = '$key|${locationKey(visit.travelFrom ?? '')}';
      final previous = unique[key];
      if (previous == null || _visitStrength(visit) > _visitStrength(previous) || (_visitStrength(visit) == _visitStrength(previous) && visit.toJson().toString().compareTo(previous.toJson().toString()) < 0)) unique[key] = visit;
    }
    final orderedVisits = unique.values.toList()..sort((a, b) {
      final strength = _visitStrength(b).compareTo(_visitStrength(a));
      return strength != 0 ? strength : a.toJson().toString().compareTo(b.toJson().toString());
    });
    for (final visit in orderedVisits) {
      final campaign = _campaign(visit);
      if (campaign == null) continue;
      if (campaign.excluded) { excluded.add(campaign); continue; }
      if (seen.add(campaign.id)) campaigns.add(campaign);
    }
    campaigns.sort(_campaignOrder);
    excluded.sort(_campaignOrder);

    final byDoctor = <String, List<TravelCampaign>>{};
    final journeys = <TravelJourney>[];
    for (final campaign in campaigns) {
      if (campaign.manual) {
        final from = normalizeLocation(campaign.from ?? '');
        final to = normalizeLocation(campaign.location);
        if (from.isEmpty || to.isEmpty || from.toUpperCase() == to.toUpperCase()) continue;
        final key = travelDoctorKey(campaign.doctorId, campaign.doctorName);
        journeys.add(_journey(campaign, from, to, campaign.date, campaign.date, 'To visit',
            id: manualTravelLegId(key, from, to, campaign.date, 'out'), manual: true));
        if (campaign.includeReturn) {
          journeys.add(_journey(campaign, to, from, campaign.date, campaign.date, 'Return trip',
              id: manualTravelLegId(key, from, to, campaign.date, 'back'), manual: true));
        }
      } else {
        byDoctor.putIfAbsent(campaign.doctorId, () => []).add(campaign);
      }
    }
    for (final entry in byDoctor.entries) {
      final ordered = [...entry.value]..sort(_campaignOrder);
      var trip = <TravelCampaign>[];
      void finish() {
        if (trip.isEmpty) return;
        _buildTrip(trip, journeys);
        trip = [];
      }
      for (final campaign in ordered) {
        if (trip.isNotEmpty) {
          final previous = trip.last;
          final difference = DateTime.utc(campaign.date.year, campaign.date.month, campaign.date.day).difference(DateTime.utc(previous.date.year, previous.date.month, previous.date.day)).inDays;
          final sameDayDifferent = difference == 0 && previous.locationIdentity != campaign.locationIdentity;
          final canConnect = previous.verified && campaign.verified && !sameDayDifferent;
          if (difference > 1 || !canConnect) finish();
        }
        trip.add(campaign);
      }
      finish();
    }

    final effective = <TravelJourney>[];
    for (final journey in journeys) {
      final raw = dateOverrides[journey.id];
      final parsed = raw == null ? null : parseCalendarDate(raw);
      effective.add(parsed == null ? journey : journey.withDate(dateOnly(parsed)));
    }
    final indexed = effective.asMap().entries.toList();
    indexed.sort((a, b) {
      final date = a.value.date.compareTo(b.value.date);
      if (date != 0) return date;
      final doctor = a.value.doctorName.compareTo(b.value.doctorName);
      if (doctor != 0) return doctor;
      return a.key.compareTo(b.key);
    });
    final ordered = <TravelJourney>[];
    for (var i = 0; i < indexed.length; i++) { ordered.add(indexed[i].value.withSequence(i)); }
    return TravelPlan(campaigns: campaigns, excluded: excluded, journeys: ordered, groups: _groups(ordered));
  }

  int _visitStrength(CampVisit visit) => (stationByCode(visit.stationCode) != null ? 8 : 0) + (visit.locationConfirmed ? 4 : 0) + (visit.includeReturn ? 2 : 0) + (visit.originalLocation != null ? 1 : 0);

  TravelCampaign? _campaign(CampVisit visit) {
    final doctor = normalizeDoctorName(visit.doctor);
    if (doctor.isEmpty) return null;
    final doctorId = visit.doctorId ?? legacyDoctorId(doctor);
    final date = dateOnly(visit.date);
    final original = normalizeLocation(visit.originalLocation ?? visit.placeLabel);
    if (isDubai(original)) {
      return TravelCampaign(id: _campaignId(doctorId, date, original, false, null), doctorId: doctorId, doctorName: doctor, date: date,
          location: original, originalLocation: original, status: CampaignLocationStatus.excluded, source: visit);
    }
    if (!visit.isManualRoute) {
      final code = visit.city.station;
      final station = stationByCode(code)!;
      return TravelCampaign(id: _campaignId(doctorId, date, code, false, null), doctorId: doctorId, doctorName: doctor, date: date,
          location: station.name, originalLocation: original, stationCode: code, status: CampaignLocationStatus.verified,
          confirmed: true, source: visit);
    }
    if (!visit.isCampaignRoute) {
      final from = normalizeLocation(visit.travelFrom ?? '');
      return TravelCampaign(id: _campaignId(doctorId, date, visit.placeLabel, true, from), doctorId: doctorId, doctorName: doctor, date: date,
          location: visit.placeLabel, originalLocation: original, status: CampaignLocationStatus.unknown,
          manual: true, from: from, includeReturn: visit.includeReturn, confirmed: true, source: visit);
    }
    final provided = visit.stationCode == null ? null : stationByCode(visit.stationCode);
    final resolved = locations.resolve(original);
    final status = provided != null ? CampaignLocationStatus.verified :
        (visit.locationStatus == CampaignLocationStatus.outside ? CampaignLocationStatus.outside :
         (visit.locationStatus == CampaignLocationStatus.verified && resolved.status != CampaignLocationStatus.verified
             ? CampaignLocationStatus.unknown : resolved.status));
    final station = provided ?? (status == CampaignLocationStatus.verified ? stationByCode(resolved.stationCode) : null);
    final location = station?.name ?? original;
    return TravelCampaign(id: _campaignId(doctorId, date, station?.code ?? location, false, null), doctorId: doctorId, doctorName: doctor, date: date,
        location: location, originalLocation: original, stationCode: station?.code, status: station != null ? CampaignLocationStatus.verified : status,
        confirmed: visit.locationConfirmed || resolved.source == 'confirmed' || status == CampaignLocationStatus.outside, source: visit);
  }

  void _buildTrip(List<TravelCampaign> trip, List<TravelJourney> output) {
    final standaloneTvc = trip.length == 1 && trip.single.stationCode == 'TVC';
    var current = homeStation;
    String? currentCode = homeStation;
    TravelCampaign? previous;
    for (final campaign in trip) {
      final destination = campaign.routeLabel;
      if (current != destination) {
        final suggested = current == homeStation || previous == null ? campaign.date : previous.date;
        final kind = current == homeStation ? 'To camp' : 'Between camps';
        final key = travelDoctorKey(campaign.doctorId, campaign.doctorName);
        output.add(_journey(campaign, current, destination, suggested, campaign.date, kind,
          id: travelLegId(key, current, destination, campaign.date), fromCode: currentCode, toCode: campaign.stationCode,
          campaignIds: previous == null ? [campaign.id] : [previous.id, campaign.id],
          roundTripKey: standaloneTvc && current == homeStation ? 'tvc:${campaign.doctorId}:${dateKey(campaign.date)}' : null));
        current = destination;
        currentCode = campaign.stationCode;
      }
      previous = campaign;
    }
    if (current != homeStation && previous != null) {
      final key = travelDoctorKey(previous.doctorId, previous.doctorName);
      output.add(_journey(previous, current, homeStation, previous.date, previous.date, 'Return to Tirur',
          id: travelLegId(key, current, homeStation, previous.date), fromCode: currentCode, toCode: homeStation,
          roundTripKey: standaloneTvc ? 'tvc:${previous.doctorId}:${dateKey(previous.date)}' : null));
    }
  }

  TravelJourney _journey(TravelCampaign campaign, String from, String to, DateTime date, DateTime campDate, String kind,
      {required String id, String? fromCode, String? toCode, bool manual = false, List<String>? campaignIds, String? roundTripKey}) {
    return TravelJourney(id: id, doctorId: campaign.doctorId, doctorName: campaign.doctorName,
        from: from, to: to, fromCode: fromCode ?? (manual ? stationByCode(from)?.code : null),
        toCode: toCode ?? (manual ? stationByCode(to)?.code : null), date: dateOnly(date), suggestedDate: dateOnly(date), campDate: dateOnly(campDate),
        kind: kind, campaignIds: campaignIds ?? [campaign.id], manual: manual, roundTripKey: roundTripKey,
        campCity: campaign.source?.city ?? CampCity.custom, campPlace: campaign.source?.isManualRoute == true ? campaign.originalLocation : null);
  }

  List<TravelGroup> _groups(List<TravelJourney> journeys) {
    final roundDates = <String, Map<String, DateTime>>{};
    for (final journey in journeys) {
      if (journey.roundTripKey == null) continue;
      roundDates.putIfAbsent(journey.roundTripKey!, () => {})[journey.kind] = journey.date;
    }
    final grouped = <String, List<TravelJourney>>{};
    for (final journey in journeys) {
      String key;
      if (journey.roundTripKey != null && roundDates[journey.roundTripKey!]?.length == 2) {
        final dates = roundDates[journey.roundTripKey!]!;
        key = 'round|TVC|${dateKey(dates['To camp']!)}|${dateKey(dates['Return to Tirur']!)}';
      } else {
        key = 'leg|${dateKey(journey.date)}|${journey.from.toUpperCase()}|${journey.to.toUpperCase()}|${journey.manual}';
      }
      grouped.putIfAbsent(key, () => []).add(journey);
    }
    final groups = <TravelGroup>[];
    for (final entry in grouped.entries) {
      final list = entry.value;
      final round = entry.key.startsWith('round|');
      final first = round ? list.firstWhere((j) => j.kind == 'To camp') : list.first;
      final doctors = list.map((j) => j.doctorId).toSet().toList()..sort();
      groups.add(TravelGroup(id: entry.key, from: first.from, to: first.to, date: first.date,
          doctorIds: doctors, journeyIds: list.map((j) => j.id).toList(), kind: round ? 'Round trip' : first.kind,
          roundTrip: round, returnDate: round ? list.firstWhere((j) => j.kind == 'Return to Tirur').date : null,
          sequence: list.map((j) => j.sequence).reduce((a, b) => a < b ? a : b)));
    }
    groups.sort((a, b) {
      final date = a.date.compareTo(b.date);
      return date != 0 ? date : a.sequence.compareTo(b.sequence);
    });
    return groups;
  }
}

String _campaignId(String doctor, DateTime date, String location, bool manual, String? from) =>
    '${Uri.encodeComponent(doctor)}|${dateKey(date)}|${manual ? 'manual:' : ''}${Uri.encodeComponent(locationKey(location))}${manual ? '|${Uri.encodeComponent(locationKey(from ?? ''))}' : ''}';

int _campaignOrder(TravelCampaign a, TravelCampaign b) {
  final date = a.date.compareTo(b.date);
  if (date != 0) return date;
  final doctor = a.doctorName.compareTo(b.doctorName);
  if (doctor != 0) return doctor;
  return a.id.compareTo(b.id);
}
