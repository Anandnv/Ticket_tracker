import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/route_planner.dart';
import 'package:karunya_camp_travel/travel_engine.dart';
import 'package:karunya_camp_travel/travel_resolution.dart';
import 'package:karunya_camp_travel/travel_validation.dart';

void main() {
  CampVisit visit(String doctor, int month, int day, CampCity city) => CampVisit(
    doctor: doctor, date: DateTime(2026, month, day), city: city,
  );
  CampVisit campaign(String doctor, int month, int day, String location, {String? code, CampaignLocationStatus status = CampaignLocationStatus.unknown, bool confirmed = false}) => CampVisit(
    doctor: doctor, date: DateTime(2026, month, day), city: CampCity.custom,
    customPlace: location, travelFrom: 'TIR', includeReturn: true,
    originalLocation: location, stationCode: code, locationStatus: status, locationConfirmed: confirmed,
  );

  test('preserves legacy ticket IDs, directions and doctor-specific routes', () {
    final visits = [visit('Suhail', 12, 3, CampCity.thrissur), visit('Suhail', 12, 4, CampCity.trivandrum)];
    expect(buildTicketLegs(visits).map((l) => l.id), [
      'Suhail|TIR-TCR|2026-12-03', 'Suhail|TCR-TVC|2026-12-04', 'Suhail|TVC-TIR|2026-12-04',
    ]);
    final plan = const TravelEngine().generate(visits);
    expect(plan.groups.map((g) => '${g.from}-${g.to}'), ['TIR-TCR', 'TCR-TVC', 'TVC-TIR']);
    expect(const TravelValidator().validate(plan).passed, isTrue);
  });

  test('groups standalone TVC as a round trip without merging connected doctors', () {
    final visits = [visit('Tahsin', 12, 10, CampCity.trivandrum), visit('Musafir', 12, 10, CampCity.trivandrum),
      visit('Suhail', 12, 10, CampCity.trivandrum), visit('Suhail', 12, 11, CampCity.thrissur)];
    final plan = const TravelEngine().generate(visits);
    final round = plan.groups.where((g) => g.roundTrip).single;
    expect(round.doctorIds.toSet(), {'doctor:musafir', 'doctor:tahsin'});
    expect(round.journeyIds, hasLength(4));
    expect(plan.groups.any((g) => g.from == 'TIR' && g.to == 'TVC' && !g.roundTrip && g.doctorIds.single == 'doctor:suhail'), isTrue);
    expect(const TravelValidator().validate(plan).passed, isTrue);
  });

  test('counts campaigns once across multiple doctors and validates December fixture', () {
    final december = [
      visit('Suhail', 12, 3, CampCity.thrissur), visit('Suhail', 12, 4, CampCity.trivandrum),
      visit('Tahsin', 12, 10, CampCity.thrissur), visit('Musafir', 12, 10, CampCity.thrissur),
      visit('Tahsin', 12, 11, CampCity.trivandrum), visit('Musafir', 12, 11, CampCity.trivandrum),
      visit('Musthafa', 12, 11, CampCity.trivandrum), visit('Musafir', 12, 17, CampCity.thrissur),
      visit('Tahsin', 12, 21, CampCity.trivandrum), visit('Musafir', 12, 21, CampCity.trivandrum),
      visit('Musthafa', 12, 21, CampCity.trivandrum), visit('Tahsin', 12, 22, CampCity.thrissur),
      visit('Musafir', 12, 22, CampCity.thrissur), visit('Musafir', 12, 29, CampCity.trivandrum),
    ];
    final plan = const TravelEngine().generate(december);
    final result = const TravelValidator().validate(plan);
    expect(result.campaignsIncluded, 8);
    expect(result.doctors, 4);
    expect(result.travelEntries, plan.groups.length);
    expect(result.passed, isTrue);
  });

  test('handles adjacent months and years with exact calendar-day connections', () {
    final visits = [visit('Suhail', 12, 31, CampCity.thrissur), CampVisit(doctor: 'Suhail', date: DateTime(2027, 1, 1), city: CampCity.trivandrum)];
    final plan = const TravelEngine().generate(visits);
    expect(plan.journeys.map((j) => '${j.from}-${j.to}'), ['TIR-TCR', 'TCR-TVC', 'TVC-TIR']);
    expect(plan.journeys[1].date, DateTime(2026, 12, 31));
    expect(plan.journeys[1].campDate, DateTime(2027, 1, 1));
    expect(const TravelValidator().validate(plan).passed, isTrue);
  });

  test('excludes only Dubai and preserves outside and unknown names', () {
    final visits = [campaign('Suhail', 12, 3, 'Dubai'), campaign('Suhail', 12, 4, 'Bengaluru', status: CampaignLocationStatus.outside),
      campaign('Tahsin', 12, 5, 'Mystery Hospital')];
    final plan = const TravelEngine().generate(visits);
    expect(plan.excluded.single.originalLocation, 'Dubai');
    expect(plan.journeys.any((j) => j.to == 'Bengaluru'), isTrue);
    expect(plan.journeys.any((j) => j.to == 'Mystery Hospital'), isTrue);
    final validation = const TravelValidator().validate(plan);
    expect(validation.status, ValidationStatus.yellow);
    expect(validation.unresolvedLocations, 1);
    expect(validation.hasErrors, isFalse);
  });

  test('known Kerala campaigns use verified codes and do not substitute unknowns', () {
    final plan = const TravelEngine().generate([campaign('Suhail', 12, 3, 'Calicut', code: 'CLT', status: CampaignLocationStatus.verified),
      campaign('Tahsin', 12, 4, 'Kochi')]);
    expect(plan.journeys.any((j) => j.to == 'CLT'), isTrue);
    expect(plan.journeys.any((j) => j.to == 'Kochi'), isTrue);
    expect(const TravelValidator().validate(plan).unresolvedLocations, 1);
  });

  test('deduplicates identical imports and flags same-day conflicts', () {
    final a = visit('Suhail', 12, 3, CampCity.thrissur);
    final plan = const TravelEngine().generate([a, a]);
    expect(plan.campaigns, hasLength(1));
    expect(plan.journeys, hasLength(2));
    final conflict = const TravelEngine().generate([a, visit('Suhail', 12, 3, CampCity.trivandrum)]);
    final validation = const TravelValidator().validate(conflict);
    expect(validation.schedulingConflicts, 1);
    expect(validation.status, ValidationStatus.red);
  });

  test('independent validation catches missing, duplicate, direction and grouping errors', () {
    final visits = [visit('Suhail', 12, 3, CampCity.thrissur), visit('Suhail', 12, 4, CampCity.trivandrum)];
    final plan = const TravelEngine().generate(visits);
    final broken = plan.copyWith(journeys: [plan.journeys.first, plan.journeys.first, plan.journeys.last], groups: []);
    final result = const TravelValidator().validate(broken);
    expect(result.missingJourneys, 1);
    expect(result.duplicateJourneys, greaterThan(0));
    expect(result.issues.any((i) => i.type == 'grouping'), isTrue);
    final corrected = applyVerifiedCorrections(visits, broken);
    expect(corrected.validation.passed, isTrue);
    expect(corrected.corrections, greaterThan(0));
  });

  test('explicit date overrides are preserved and invalid overrides are conflicts', () {
    final visits = [visit('Suhail', 12, 3, CampCity.thrissur)];
    final valid = {'Suhail|TCR-TIR|2026-12-03': '2026-12-04'};
    final plan = const TravelEngine().generate(visits, dateOverrides: valid);
    expect(plan.journeys.last.date, DateTime(2026, 12, 4));
    expect(const TravelValidator().validate(plan, dateOverrides: valid).passed, isTrue);
    final invalid = {'Suhail|TCR-TIR|2026-12-03': '2026-12-02'};
    final bad = const TravelEngine().generate(visits, dateOverrides: invalid);
    expect(const TravelValidator().validate(bad, dateOverrides: invalid).schedulingConflicts, 1);
  });

  test('resolves misspellings and confirmed aliases without guessing ambiguous cities', () {
    const resolver = LocationResolver();
    expect(resolver.resolve('Thrisur').stationCode, 'TCR');
    expect(resolver.resolve('TVM').stationCode, 'TVC');
    expect(resolver.resolve('Kochi').candidates.toSet(), {'ERS', 'ERN'});
    expect(resolver.resolve('Kochi').requiresReview, isTrue);
    expect(resolver.resolve('Mystery', suggestedStationCode: 'ZZZ').stationCode, isNull);
    final confirmed = LocationResolver(aliases: const [LocationAlias(alias: 'Kochi', location: 'Ernakulam Junction', stationCode: 'ERS', status: CampaignLocationStatus.verified)]);
    expect(confirmed.resolve('Kochi').stationCode, 'ERS');
    expect(confirmed.resolve('Kochi').requiresReview, isFalse);
  });

  test('doctor suggestions never auto-merge similar identities', () {
    const resolver = DoctorResolver(doctors: defaultDoctors);
    expect(resolver.resolve('MUSAFIR\'S').doctor?.id, 'doctor:musafir');
    expect(resolver.resolve('Dr Suhail').doctor?.id, 'doctor:suhail');
    final suggestion = resolver.resolve('Dr. Mustafa', suggestedId: 'doctor:musthafa');
    expect(suggestion.doctor, isNull);
    expect(suggestion.candidates.single.id, 'doctor:musthafa');
    expect(resolver.resolve('Unknown', suggestedId: 'doctor:invented').doctor, isNull);
    final confirmed = DoctorResolver(doctors: defaultDoctors, aliases: const [DoctorAlias(alias: 'Mustafa', doctorId: 'doctor:musthafa')]);
    expect(confirmed.resolve('Mustafa').doctor?.id, 'doctor:musthafa');
  });
}
