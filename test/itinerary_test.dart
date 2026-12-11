import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/main.dart';

void main() {
  group('buildTicketLegs', () {
    test('connects consecutive Thrissur then Trivandrum camps', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      ]);
      expect(legs.map((e) => '${e.from}-${e.to}'), unorderedEquals(['TIR-TCR', 'TCR-TVC', 'TVC-TIR']));
    });

    test('connects consecutive camps in reverse order too', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
        CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      ]);
      expect(legs.map((e) => '${e.from}-${e.to}'), unorderedEquals(['TIR-TVC', 'TVC-TCR', 'TCR-TIR']));
    });

    test('returns to Tirur and starts a new trip after a gap over one day', () {
      final legs = buildTicketLegs([
        CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 6), city: CampCity.trivandrum),
      ]);
      expect(legs.map((e) => '${e.from}-${e.to}'), unorderedEquals(['TIR-TCR', 'TCR-TIR', 'TIR-TVC', 'TVC-TIR']));
    });
  });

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
}
