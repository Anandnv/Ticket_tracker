import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/plan_parser.dart';

import 'fixtures/october_plan.dart';

void main() {
  test('parses the complete October plan with a plural, colon heading', () {
    final result = parseTourPlanDetailed(octoberPlan);

    expect(result.monthLabel, 'October 2026');
    expect(result.warnings, isEmpty);
    expect(result.visits.length, 19);
    expect(result.visits.where((v) => v.city == CampCity.trivandrum).length, 12);
    expect(result.visits.where((v) => v.city == CampCity.thrissur).length, 7);
    expect(result.visits.map((v) => '${v.dateKey}|${v.city.name}|${v.doctor}').toSet(), {
      '2026-10-01|trivandrum|Tahsin',
      '2026-10-01|trivandrum|Musthafa',
      '2026-10-01|trivandrum|Musafir',
      '2026-10-08|thrissur|Suhail',
      '2026-10-08|thrissur|Musafir',
      '2026-10-09|trivandrum|Suhail',
      '2026-10-09|trivandrum|Musafir',
      '2026-10-12|thrissur|Tahsin',
      '2026-10-12|thrissur|Musafir',
      '2026-10-13|trivandrum|Tahsin',
      '2026-10-13|trivandrum|Musthafa',
      '2026-10-13|trivandrum|Musafir',
      '2026-10-22|thrissur|Suhail',
      '2026-10-23|trivandrum|Suhail',
      '2026-10-28|thrissur|Tahsin',
      '2026-10-28|thrissur|Musafir',
      '2026-10-29|trivandrum|Tahsin',
      '2026-10-29|trivandrum|Musthafa',
      '2026-10-29|trivandrum|Musafir',
    });
  });

  for (final heading in [
    'VISIT OCTOBER 2026',
    'VISIT: OCTOBER 2026',
    'VISITS OCTOBER 2026',
    'VISITS : OCTOBER 2026',
    'visits:october 2026',
  ]) {
    test('accepts heading $heading', () {
      final result = parseTourPlanDetailed('''
$heading
TVM:
Visit#1: October 1 - Dr. Tahsin
''');
      expect(result.visits.single.date, DateTime(2026, 10, 1));
      expect(result.warnings, isEmpty);
    });
  }

  test('reports a short unknown month as a format error', () {
    expect(
      () => parseTourPlanDetailed('VISITS: XY 2026\nTVM:\nVisit#1: 1 - Dr. Tahsin'),
      throwsFormatException,
    );
  });
}
