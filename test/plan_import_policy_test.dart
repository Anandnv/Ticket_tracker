import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/plan_import_policy.dart';
import 'package:karunya_camp_travel/route_planner.dart';
import 'package:karunya_camp_travel/travel_resolution.dart';

void main() {
  CampVisit visit(String doctor, int month, int day, CampCity city,
          {String? originalLocation, String? doctorId, int year = 2026}) =>
      CampVisit(
        doctor: doctor,
        date: DateTime(year, month, day),
        city: city,
        originalLocation: originalLocation,
        doctorId: doctorId,
      );

  PlanImportPreview preview(
    List<CampVisit> existing,
    List<CampVisit> incoming,
    PlanImportMode mode, {
    Map<String, bool> booked = const {},
    Map<String, String> dates = const {},
    LocationResolver locations = const LocationResolver(),
  }) =>
      previewPlanImport(
        existing: existing,
        incoming: incoming,
        mode: mode,
        booked: booked,
        dateOverrides: dates,
        locations: locations,
      );

  group('Keep old plans + add new', () {
    test('retains all months and skips exact duplicates without replacing the old copy', () {
      final october = visit('Suhail', 10, 1, CampCity.thrissur);
      final old = visit('Suhail', 12, 3, CampCity.thrissur, originalLocation: 'old copy');
      final sameMonth = visit('Tahsin', 12, 8, CampCity.trivandrum);
      final january = visit('Musafir', 1, 7, CampCity.thrissur, year: 2027);
      final existing = [october, old, sameMonth, january];
      final duplicate = visit('Dr. Suhail', 12, 3, CampCity.thrissur, doctorId: 'doctor:suhail');
      final added = visit('Tahsin', 12, 5, CampCity.thrissur);
      final incoming = [duplicate, added];

      final result = preview(existing, incoming, PlanImportMode.keepExisting);

      expect(result.visits, hasLength(5));
      expect(result.visits, containsAll([october, old, sameMonth, january, added]));
      expect(identical(result.visits[1], old), isTrue);
      expect(result.visits.any((v) => identical(v, duplicate)), isFalse);
      expect(result.addedCount, 1);
      expect(result.duplicateCount, 1);
      expect(result.conflicts, isEmpty);
      expect(existing, [october, old, sameMonth, january]);
      expect(incoming, [duplicate, added]);
    });

    test('does not collapse visits that were already duplicated in the old plan', () {
      final first = visit('Suhail', 12, 3, CampCity.thrissur, originalLocation: 'first');
      final second = visit('Suhail', 12, 3, CampCity.thrissur, originalLocation: 'second');
      final incoming = visit('Suhail', 12, 3, CampCity.thrissur);

      final result = preview([first, second], [incoming], PlanImportMode.keepExisting);

      expect(result.visits, hasLength(2));
      expect(identical(result.visits[0], first), isTrue);
      expect(identical(result.visits[1], second), isTrue);
      expect(result.duplicateCount, 1);
      expect(result.addedCount, 0);
    });

    test('an exact manual duplicate preserves the old return choice and ticket marks', () {
      final date = DateTime(2026, 12, 13);
      final old = CampVisit(
        doctor: 'Suhail', date: date, city: CampCity.custom,
        travelFrom: 'Tirur', customPlace: 'Kozhikode', includeReturn: true,
      );
      final incoming = CampVisit(
        doctor: 'Dr. Suhail', doctorId: 'doctor:suhail', date: date, city: CampCity.custom,
        travelFrom: ' TIRUR ', customPlace: ' kozhikode ', includeReturn: false,
      );
      final legs = buildTicketLegs([old]);
      final returnId = legs.last.id;
      final booked = {returnId: true};
      final dates = {returnId: '2026-12-14'};

      final result = preview([old], [incoming], PlanImportMode.keepExisting, booked: booked, dates: dates);

      expect(result.visits, hasLength(1));
      expect(identical(result.visits.single, old), isTrue);
      expect(result.visits.single.includeReturn, isTrue);
      expect(result.duplicateCount, 1);
      expect(result.reconciliation.booked, {returnId: true});
      expect(result.reconciliation.dateOverrides, {returnId: '2026-12-14'});
      expect(booked, {returnId: true});
      expect(dates, {returnId: '2026-12-14'});
    });

    test('keeps different places for the same doctor and date with a warning', () {
      final old = visit('Anand', 12, 23, CampCity.thrissur);
      final incoming = visit('Dr. Anand', 12, 23, CampCity.trivandrum);

      final result = preview([old], [incoming], PlanImportMode.keepExisting);

      expect(result.visits, [old, incoming]);
      expect(result.addedCount, 1);
      expect(result.duplicateCount, 0);
      expect(result.conflicts, hasLength(1));
      expect(result.conflicts.single.doctor, 'Anand');
      expect(result.conflicts.single.date, DateTime(2026, 12, 23));
      expect(result.conflicts.single.locations, ['Thrissur', 'Trivandrum']);
    });

    test('detects a conflict wholly inside the import and ignores old-only conflicts', () {
      final oldOnly = [
        visit('Suhail', 12, 3, CampCity.thrissur),
        visit('Suhail', 12, 3, CampCity.trivandrum),
      ];
      final incoming = [
        visit('Anand', 12, 23, CampCity.thrissur),
        visit('Anand', 12, 23, CampCity.trivandrum),
      ];

      final kept = preview(oldOnly, incoming, PlanImportMode.keepExisting);
      final replaced = preview(oldOnly, incoming, PlanImportMode.replaceAll);

      expect(kept.conflicts, hasLength(1));
      expect(kept.conflicts.single.doctor, 'Anand');
      expect(replaced.conflicts, hasLength(1));
      expect(replaced.conflicts.single.doctor, 'Anand');
    });

    test('different doctors or dates are not conflicts and station aliases are equivalent', () {
      final old = visit('Suhail', 12, 3, CampCity.thrissur);
      final otherDoctor = visit('Tahsin', 12, 3, CampCity.trivandrum);
      final otherDate = visit('Suhail', 12, 4, CampCity.trivandrum);
      expect(preview([old], [otherDoctor, otherDate], PlanImportMode.keepExisting).conflicts, isEmpty);

      final tvm = visit('Suhail', 12, 5, CampCity.trivandrum);
      final alias = CampVisit(
        doctor: 'Suhail', date: DateTime(2026, 12, 5), city: CampCity.custom,
        customPlace: 'Thiruvananthapuram', travelFrom: 'TIR',
        originalLocation: 'TVM', stationCode: 'TVC', locationStatus: CampaignLocationStatus.verified,
      );
      expect(preview([tvm], [alias], PlanImportMode.keepExisting).conflicts, isEmpty);
    });

    test('warns about lost booked marks and dates when an adjacent visit changes routes', () {
      final old = visit('Suhail', 12, 3, CampCity.thrissur);
      final added = visit('Suhail', 12, 4, CampCity.trivandrum);
      final legs = buildTicketLegs([old]);
      final outbound = 'Suhail|TIR-TCR|2026-12-03';
      final removed = 'Suhail|TCR-TIR|2026-12-03';
      final booked = {for (final leg in legs) leg.id: true};
      final dates = {for (final leg in legs) leg.id: '2026-12-02'};

      final result = preview([old], [added], PlanImportMode.keepExisting, booked: booked, dates: dates);

      expect(result.visits, [old, added]);
      expect(result.reconciliation.keptBooked, 1);
      expect(result.reconciliation.droppedBooked, 1);
      expect(result.reconciliation.keptOverrides, 1);
      expect(result.reconciliation.droppedOverrides, 1);
      expect(result.reconciliation.booked, {outbound: true});
      expect(result.reconciliation.dateOverrides, {outbound: '2026-12-02'});
      expect(result.reconciliation.booked.containsKey(removed), isFalse);
      expect(booked, hasLength(2));
      expect(dates, hasLength(2));
    });
  });

  group('Replace old plans with new', () {
    test('removes visits in every month and keeps only the imported plan', () {
      final existing = [
        visit('Suhail', 10, 1, CampCity.thrissur),
        visit('Tahsin', 12, 3, CampCity.thrissur),
        visit('Musafir', 1, 7, CampCity.trivandrum, year: 2027),
      ];
      final incoming = visit('Suhail', 12, 5, CampCity.trivandrum);

      final result = preview(existing, [incoming], PlanImportMode.replaceAll);

      expect(result.visits, [incoming]);
      expect(result.addedCount, 1);
      expect(result.duplicateCount, 0);
      expect(result.conflicts, isEmpty);
      expect(existing, hasLength(3));
    });

    test('preserves only matching ticket IDs and reports all lost marks and dates', () {
      final retained = visit('Suhail', 12, 3, CampCity.thrissur);
      final removed = visit('Tahsin', 10, 1, CampCity.trivandrum);
      final newVisit = visit('Musafir', 1, 7, CampCity.thrissur, year: 2027);
      final legs = buildTicketLegs([retained, removed]);
      final booked = {for (final leg in legs) leg.id: true};
      final dates = {for (final leg in legs) leg.id: '2026-12-02'};
      final matching = buildTicketLegs([retained]).map((leg) => leg.id).toSet();

      final result = preview([retained, removed], [retained, newVisit], PlanImportMode.replaceAll,
          booked: booked, dates: dates);

      expect(result.visits, [retained, newVisit]);
      expect(result.reconciliation.keptBooked, 2);
      expect(result.reconciliation.droppedBooked, 2);
      expect(result.reconciliation.keptOverrides, 2);
      expect(result.reconciliation.droppedOverrides, 2);
      expect(result.reconciliation.booked.keys.toSet(), matching);
      expect(result.reconciliation.dateOverrides.keys.toSet(), matching);
    });
  });

  test('previews ticket losses from aliases confirmed by the import', () {
    final old = CampVisit(
      doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.custom,
      customPlace: 'Camp X', travelFrom: 'TIR', includeReturn: true,
      originalLocation: 'Camp X', locationStatus: CampaignLocationStatus.unknown,
    );
    final incoming = visit('Tahsin', 12, 5, CampCity.thrissur);
    final booked = {for (final leg in buildTicketLegs([old])) leg.id: true};
    const alias = LocationAlias(alias: 'Camp X', location: 'Thrissur', stationCode: 'TCR', status: CampaignLocationStatus.verified);

    final result = preview([old], [incoming], PlanImportMode.keepExisting,
        booked: booked, locations: const LocationResolver(aliases: [alias]));

    expect(booked, hasLength(2));
    expect(result.reconciliation.droppedBooked, 2);
    expect(result.reconciliation.booked, isEmpty);
  });

  test('merges import aliases for accurate previews and later persistence', () {
    const old = LocationAlias(alias: 'Camp', location: 'Thrissur', stationCode: 'TCR', status: CampaignLocationStatus.verified);
    const replacement = LocationAlias(alias: ' CAMP ', location: 'Trivandrum', stationCode: 'TVC', status: CampaignLocationStatus.verified);
    const separate = LocationAlias(alias: 'Other', location: 'Other', status: CampaignLocationStatus.unknown);
    expect(mergePlanImportLocationAliases([old, separate], [replacement]), [replacement, separate]);

    const oldDoctor = DoctorAlias(alias: 'Dr. Suhail', doctorId: 'old');
    const newDoctor = DoctorAlias(alias: 'suhail', doctorId: 'new');
    expect(mergePlanImportDoctorAliases([oldDoctor], [newDoctor]), [newDoctor]);
  });
}
