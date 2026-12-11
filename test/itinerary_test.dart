import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/main.dart';

void main() {
  group('buildTicketLegs', () {
    test('connects consecutive Thrissur then Trivandrum camps', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      ]);

      expect(
        legs.map((e) => '${e.from}-${e.to}').toList(),
        ['TIR-TCR', 'TCR-TVC', 'TVC-TIR'],
      );
    });

    test('connects consecutive camps in reverse order too', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
        CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      ]);

      expect(
        legs.map((e) => '${e.from}-${e.to}').toList(),
        ['TIR-TVC', 'TVC-TCR', 'TCR-TIR'],
      );
    });

    test('returns to Tirur and starts a new trip after a gap over one day', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 6), city: CampCity.trivandrum),
      ]);

      expect(
        legs.map((e) => '${e.from}-${e.to}').toList(),
        ['TIR-TCR', 'TCR-TIR', 'TIR-TVC', 'TVC-TIR'],
      );
    });

    test('same-city consecutive days do not create an inter-city ticket', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Asha', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
        CampVisit(doctor: 'Asha', date: DateTime(2026, 12, 11), city: CampCity.thrissur),
      ]);

      expect(
        legs.map((e) => '${e.from}-${e.to}').toList(),
        ['TIR-TCR', 'TCR-TIR'],
      );
      // Return should be suggested on the last camp day.
      expect(legs.last.suggestedDate, DateTime(2026, 12, 11));
    });

    test('normalizes doctor names for grouping', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: ' suhail ', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      ]);

      // Should be treated as one doctor/one trip, not two.
      expect(legs.where((l) => l.from == 'TIR' && l.to == 'TCR').length, 1);
      expect(legs.map((e) => '${e.from}-${e.to}').toList(), ['TIR-TCR', 'TCR-TVC', 'TVC-TIR']);
    });

    test('leg IDs are stable and date-only', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3, 14, 30), city: CampCity.thrissur),
      ]);

      // One visit produces an outbound + return leg.
      expect(legs.map((l) => l.id).toList(), [
        'Suhail|TIR-TCR|2026-12-03',
        'Suhail|TCR-TIR|2026-12-03',
      ]);
    });
  });

  group('parseTourPlan', () {
    test('parses the shared December tour-plan style', () {
      const text = '''
Dr. TAHSIN, Dr. SUHAIL'S, Dr. MUSAFIR'S & Dr. MUSTHAFA'S VISIT DECEMBER 2026
TVM:
Visit #1 : December 4 (Friday) - Dr. Suhail
Visit #2 : December 11 (Friday) - Dr. Tahsin, Dr. Musafir and Dr. Musthafa
Thrissur:
Visit #1 : December 3 (Thursday) - Dr. Suhail
Visit #2: December 10 (Thursday) - Dr. Tahsin and Dr. Musafir
''';
      final visits = parseTourPlan(text);
      expect(visits.length, 7);
      expect(visits.where((v) => v.city == CampCity.trivandrum).length, 4);
      expect(visits.where((v) => v.city == CampCity.thrissur).length, 3);
    });

    test('throws when the month heading is missing', () {
      expect(() => parseTourPlan('Thrissur:\nVisit #1: 3 - Dr. Suhail'), throwsFormatException);
    });

    test('throws when no visits can be parsed', () {
      expect(
        () => parseTourPlan('VISIT DECEMBER 2026\nThrissur:\n(no visits listed)'),
        throwsFormatException,
      );
    });

    test('dedupes identical visits and reports warning', () {
      const text = '''
VISIT DECEMBER 2026
Thrissur:
Visit #1: December 3 (Thursday) - Dr. Suhail
Visit #2: December 3 (Thursday) - Dr. Suhail
''';
      final result = parseTourPlanDetailed(text);
      expect(result.visits.length, 1);
      expect(result.warnings.any((w) => w.toLowerCase().contains('duplicate')), isTrue);
    });

    test('accepts TVM/Trissur city headers with hospital names', () {
      const text = '''
VISIT JANUARY 2027
TVM: (SP Medifort)
Visit #1: January 5 (Tuesday) - Dr. Tahsin
Trissur: (Atreya Hospital)
Visit #1: January 6 (Wednesday) - Dr. Tahsin
''';
      final visits = parseTourPlan(text);
      expect(visits.length, 2);
      expect(visits[0].city, CampCity.trivandrum);
      expect(visits[1].city, CampCity.thrissur);
    });

    test('warns when a visit line has no doctor name', () {
      const text = '''
VISIT DECEMBER 2026
Thrissur:
Visit #1: December 3 (Thursday) - TBA
''';
      expect(() => parseTourPlanDetailed(text), throwsFormatException);
    });

    test('warns on unparseable visit lines but keeps valid ones', () {
      const text = '''
VISIT DECEMBER 2026
Thrissur:
Visit #1: December 3 (Thursday) - Dr. Suhail
Visit #2: TBD - Dr. Musafir
''';
      final result = parseTourPlanDetailed(text);
      expect(result.visits.length, 1);
      expect(result.visits.single.doctor, 'Suhail');
      expect(result.warnings.any((w) => w.contains('Could not parse')), isTrue);
    });
  });

  group('reconcileState', () {
    test('keeps booking and override for legs that still exist', () {
      final oldLegs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
      ]);
      // Old plan: TIR->TCR (Dec 3), TCR->TIR (Dec 3).
      expect(oldLegs.map((l) => l.id).toList(), [
        'Suhail|TIR-TCR|2026-12-03',
        'Suhail|TCR-TIR|2026-12-03',
      ]);

      final newLegs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      ]);
      // New plan continues to TVC next day, so the old TCR->TIR return is replaced.

      final booked = {for (final l in oldLegs) l.id: true};
      final overrides = {for (final l in oldLegs) l.id: '2026-12-02'};

      final result = reconcileState(
        newLegs: newLegs,
        previousBooked: booked,
        previousDateOverrides: overrides,
      );

      expect(result.booked['Suhail|TIR-TCR|2026-12-03'], isTrue);
      expect(result.dateOverrides['Suhail|TIR-TCR|2026-12-03'], '2026-12-02');
      // Old return leg is no longer valid because the trip continues.
      expect(result.booked.containsKey('Suhail|TCR-TIR|2026-12-03'), isFalse);
      expect(result.droppedBooked, 1);
      expect(result.droppedOverrides, 1);
      expect(result.keptBooked, 1);
    });

    test('drops booking state for legs that no longer exist', () {
      final oldLegs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
      ]);
      // Old plan: TIR->TCR, TCR->TIR (2 legs).
      expect(oldLegs.length, 2);

      final newLegs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
      ]);
      // Different camp date => completely different leg IDs.

      final result = reconcileState(
        newLegs: newLegs,
        previousBooked: {for (final l in oldLegs) l.id: true},
        previousDateOverrides: {for (final l in oldLegs) l.id: '2026-12-02'},
      );

      for (final leg in oldLegs) {
        expect(result.booked.containsKey(leg.id), isFalse);
      }
      expect(result.droppedBooked, 2);
      expect(result.droppedOverrides, 2);
      expect(result.keptBooked, 0);
    });
  });
}
