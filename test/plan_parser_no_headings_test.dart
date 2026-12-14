import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/plan_parser.dart';
import 'package:karunya_camp_travel/route_planner.dart';
import 'package:karunya_camp_travel/travel_ai.dart';

void main() {
  for (final title in [
    'dr. anand', 'dr.anand', 'dr anand', 'dr-anand', 'DR. ANAND',
    'Dr.  Anand', 'Dr - Anand', 'Dr. - Anand', 'Dr–Anand', 'Dr—Anand',
  ]) {
    test('accepts doctor title spelling: $title', () {
      final result = parseTourPlanDetailed('December 14 2026 TVM - $title');
      expect(result.visits.single.doctor, 'Anand');
      expect(result.visits.single.date, DateTime(2026, 12, 14));
      expect(result.visits.single.city, CampCity.trivandrum);
      expect(result.warnings, isEmpty);
      expect(normalizeDoctorName(title), 'Anand');
      expect(visitDoctorIdentity(title), visitDoctorIdentity('Anand'));
    });
  }

  test('doctor title variants can be mixed with commas and existing initials', () {
    final result = parseTourPlanDetailed('''
December 2026
TVM:
14 - dr.Anand, dr.sandeep and dr-hareesh
15 - DR. A. Kumar, Dr. Dr. Anand
''');
    expect(result.visits.map((visit) => visit.doctor), ['Anand', 'Hareesh', 'Sandeep', 'A. Kumar', 'Anand']);
    expect(normalizeDoctorName('Dr. Dr. Anand'), 'Anand');
    expect(result.warnings, isEmpty);
  });

  test('doctor title matching does not strip names beginning with Dr', () {
    final result = parseTourPlanDetailed('''
13/12/26 TVM - Dr. Drew
14/12/26 TVM - dr-Dravid
15/12/26 TVM - dr Drake
''');
    expect(result.visits.map((visit) => visit.doctor), ['Drew', 'Dravid', 'Drake']);
    expect(normalizeDoctorName('Drew'), 'Drew');
    expect(normalizeDoctorName('Dravid'), 'Dravid');
    expect(normalizeDoctorName('Drake'), 'Drake');
    expect(result.warnings, isEmpty);
  });

  test('doctor title variants and dashless day rows preserve Calicut and the conflict', () {
    final draft = analyzeTourPlan('''
December 2026

calicut

14  dr.Anand , dr.sandeep
18 dr.hareesh
23 dr.anand

trivandrum

23 dr.Anand
18 dr.sandeep
26 dr.Hareesh
''');
    expect(draft.entries, hasLength(7));
    expect(draft.entries.take(4).every((entry) => entry.originalLocation == 'calicut'), isTrue);
    expect(draft.entries.skip(4).every((entry) => entry.city == CampCity.trivandrum), isTrue);
    final prepared = const HybridImportService(doctors: []).prepare(draft);
    expect(prepared.needsDetails, isFalse);
    final result = prepared.resolve();
    expect(result.visits, hasLength(7));
    expect(result.visits.where((visit) => visit.stationCode == 'CLT'), hasLength(4));
    expect(result.visits.where((visit) => visit.city == CampCity.trivandrum), hasLength(3));
    expect(result.warnings.single, allOf(contains('Conflict'), contains('Dr. Anand'), contains('2026-12-23'), contains('Kozhikode'), contains('Trivandrum')));
  });

  test('day-only rows accept whitespace and optional punctuation', () {
    final result = parseTourPlanDetailed('''
December 2026
TVM:
14  dr.Anand
15 - dr-sandeep
16: dr. hareesh
17. dr anand
18, dr.sandeep
19 – dr.hareesh
20 — dr.anand
21st dr.sandeep
22 (Tuesday) dr.hareesh
23 Wednesday dr.anand
''');
    expect(result.visits.map((visit) => visit.date.day), [14, 15, 16, 17, 18, 19, 20, 21, 22, 23]);
    expect(result.visits.map((visit) => visit.doctor), ['Anand', 'Sandeep', 'Hareesh', 'Anand', 'Sandeep', 'Hareesh', 'Anand', 'Sandeep', 'Hareesh', 'Anand']);
    expect(result.warnings, isEmpty);
  });

  test('dashless day-only rows still ask for a missing month and year', () {
    final draft = analyzeTourPlan('14 dr.Anand');
    expect(draft.needsYear, isTrue);
    expect(draft.needsMonth, isTrue);
    expect(draft.needsLocations, isTrue);
    final result = draft.resolve(defaultYear: 2026, defaultMonth: 12, locations: {0: CampCity.trivandrum});
    expect(result.visits.single.date, DateTime(2026, 12, 14));
    expect(result.visits.single.doctor, 'Anand');
  });

  test('day-only rows do not reinterpret years or numeric dates', () {
    final draft = analyzeTourPlan('''
December 2026
TVM:
13-11-26 - Dr. Anand
14 dr.Sandeep
''');
    expect(draft.entries.map((entry) => [entry.day, entry.month, entry.year]), [[13, 11, 2026], [14, 12, 2026]]);
    expect(draft.warnings, isEmpty);
    expect(dayOnlyFromPlanRow('2026'), isNull);
    expect(dayOnlyFromPlanRow('13-11-26 - Dr. Anand'), isNull);
    expect(dayOnlyFromPlanRow('14/12/26 - Dr. Anand'), isNull);
    expect(dayOnlyFromPlanRow('14 - 15 Dr. Anand'), isNull);
  });

  test('dashless day-only rows still validate the calendar', () {
    final draft = analyzeTourPlan('February 2026\nTVM:\n30 dr.Anand');
    expect(draft.entries.single.day, 30);
    expect(() => draft.resolve(), throwsFormatException);
  });

  test('parses dated doctor rows without headings or visit numbers', () {
    final result = parseTourPlanDetailed('''
October 1 2026 TVM - Dr. Tahsin
October 8 2026 Thrissur - Dr. Suhail
''');
    expect(result.visits.length, 2);
    expect(result.visits[0].date, DateTime(2026, 10, 1));
    expect(result.visits[0].city, CampCity.trivandrum);
    expect(result.visits[1].date, DateTime(2026, 10, 8));
    expect(result.visits[1].city, CampCity.thrissur);
    expect(result.monthLabel, 'October 2026');
  });

  test('requires a year and a separate location for each unresolved visit', () {
    final draft = analyzeTourPlan('''
October 1 - Dr. Tahsin and Dr. Musthafa
October 9 - Dr. Suhail
''');
    expect(draft.entries.length, 3);
    expect(draft.needsYear, isTrue);
    expect(draft.needsMonth, isFalse);
    expect(draft.needsLocations, isTrue);
    expect(() => draft.resolve(), throwsFormatException);
    expect(() => draft.resolve(defaultYear: 2026), throwsFormatException);
    final result = draft.resolve(defaultYear: 2026, locations: {
      0: CampCity.trivandrum,
      1: CampCity.thrissur,
      2: CampCity.trivandrum,
    });
    expect(result.visits.length, 3);
    expect(result.visits.where((v) => v.city == CampCity.thrissur).single.doctor, 'Musthafa');
    expect(result.warnings.any((w) => w.contains('Conflict')), isFalse);
  });

  test('plain day and doctor rows can be completed without any heading', () {
    final draft = analyzeTourPlan('13 - Dr. Anand');
    expect(draft.needsYear, isTrue);
    expect(draft.needsMonth, isTrue);
    expect(draft.needsLocations, isTrue);
    final result = draft.resolve(
      defaultYear: 2026,
      defaultMonth: 12,
      locations: {0: CampCity.thrissur},
    );
    expect(result.visits.single.date, DateTime(2026, 12, 13));
  });

  test('city labels remain optional context rather than required headings', () {
    final result = parseTourPlanDetailed('''
2026
TVM:
October 1 - Dr. Tahsin
Thrissur:
October 8 - Dr. Suhail
''');
    expect(result.visits.length, 2);
    expect(result.visits[0].city, CampCity.trivandrum);
    expect(result.visits[1].city, CampCity.thrissur);
  });

  test('asks for a month when only a day and year are known', () {
    final draft = analyzeTourPlan('''
2026
Thrissur:
Visit #1: 13 - Dr. Anand
''');
    expect(draft.needsMonth, isTrue);
    expect(draft.needsYear, isFalse);
    expect(() => draft.resolve(), throwsFormatException);
    expect(draft.resolve(defaultMonth: 12).visits.single.date, DateTime(2026, 12, 13));
  });

  test('retains per-row years and asks for genuinely ambiguous years', () {
    final draft = analyzeTourPlan('''
TVM October 1 2026 - Dr. Tahsin
TVM November 2 2027 - Dr. Suhail
TVM October 3 - Dr. Anand
''');
    expect(draft.needsYear, isTrue);
    expect(draft.needsMonth, isFalse);
    final result = draft.resolve(defaultYear: 2028);
    final byName = {for (final visit in result.visits) visit.doctor: visit.date};
    expect(byName['Tahsin'], DateTime(2026, 10, 1));
    expect(byName['Suhail'], DateTime(2027, 11, 2));
    expect(byName['Anand'], DateTime(2028, 10, 3));
    expect(result.monthLabel, isNull);
  });

  test('understands numeric day/month/year without headings', () {
    final result = parseTourPlanDetailed('13/12/26 TVM - Dr. Anand');
    expect(result.visits.single.date, DateTime(2026, 12, 13));
    expect(result.visits.single.city, CampCity.trivandrum);
  });

  test('does not roll invalid dates into a different month', () {
    final draft = analyzeTourPlan('February 31 2026 TVM - Dr. Anand');
    expect(() => draft.resolve(), throwsFormatException);
    expect(() => analyzeTourPlan('13/13/2026 TVM - Dr. Anand'), throwsFormatException);
  });

  test('does not carry a known city into an unrecognised city section', () {
    final draft = analyzeTourPlan('''
TVM:
October 1 2026 - Dr. Tahsin
Kochi:
October 2 2026 - Dr. Anand
''');
    expect(draft.entries.first.city, CampCity.trivandrum);
    expect(draft.entries.last.city, isNull);
    expect(draft.needsLocations, isTrue);
    expect(() => draft.resolve(), throwsFormatException);
  });

  test('an unknown inline place does not inherit the previous city', () {
    final draft = analyzeTourPlan('''
TVM:
October 1 2026 - Dr. Tahsin
Kochi, October 2 2026 - Dr. Anand
October 3 2026 - Dr. Suhail
''');
    expect(draft.entries[0].city, CampCity.trivandrum);
    expect(draft.entries[1].city, isNull);
    expect(draft.entries[2].city, isNull);
  });

  test('an unknown place after the date does not inherit the previous city', () {
    final draft = analyzeTourPlan('''
TVM:
October 1 2026 - Dr. Tahsin
October 2 2026 Kochi - Dr. Anand
''');
    expect(draft.entries.first.city, CampCity.trivandrum);
    expect(draft.entries.last.city, isNull);
  });

  test('finds a two-digit year in another numeric date', () {
    final result = parseTourPlanDetailed('''
13/12/26 TVM - Dr. Anand
14/12 TVM - Dr. Suhail
''');
    expect(result.visits.last.date, DateTime(2026, 12, 14));
  });

  test('warns about unnumbered rows without a usable date', () {
    final result = parseTourPlanDetailed('''
13/12/2026 TVM - Dr. Anand
TBD - Dr. Suhail
''');
    expect(result.visits.length, 1);
    expect(result.warnings.any((w) => w.contains('Could not parse')), isTrue);
  });

  test('an unresolved visit can use a custom place and explicit return route', () {
    final draft = analyzeTourPlan('December 13 2026 - Dr. Anand');
    expect(draft.needsLocations, isTrue);
    expect(
      () => draft.resolve(customRoutes: {
        0: const ManualImportRoute(from: '', to: 'Kochi', includeReturn: true),
      }),
      throwsFormatException,
    );
    final result = draft.resolve(customRoutes: {
      0: const ManualImportRoute(from: 'TIR', to: 'Kochi', includeReturn: true),
    });
    expect(result.visits.single.placeLabel, 'Kochi');
    expect(result.visits.single.travelFrom, 'TIR');
    expect(result.visits.single.includeReturn, isTrue);
    final legs = buildTicketLegs(result.visits);
    expect(legs.map((leg) => '${leg.from}->${leg.to}'), ['TIR->Kochi', 'Kochi->TIR']);
  });

  test('asks rather than guessing when a row names both locations', () {
    final draft = analyzeTourPlan('''
Thrissur:
October 1 2026 TVM Thrissur - Dr. Anand
''');
    expect(draft.needsLocations, isTrue);
    final result = draft.resolve(locations: {0: CampCity.trivandrum});
    expect(result.visits.single.city, CampCity.trivandrum);
  });
}
