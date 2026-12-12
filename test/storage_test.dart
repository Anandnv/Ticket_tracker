import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karunya_camp_travel/main.dart';

void main() {
  group('AppStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('fresh load is empty without saving over existing data', () async {
      final storage = AppStorage();
      final result = await storage.load();
      expect(result.status, LoadStatus.fresh);
      expect(result.state.visits, isEmpty);
      expect(result.state.booked, isEmpty);
      expect(result.state.dateOverrides, isEmpty);
      expect((await SharedPreferences.getInstance()).getString(kStorageKey), isNull);
    });

    test('explicit empty state remains empty after restart', () async {
      final storage = AppStorage();
      await storage.save(const AppState.empty());
      final result = await storage.load();
      expect(result.status, LoadStatus.loaded);
      expect(result.state.visits, isEmpty);
      expect(result.state.booked, isEmpty);
      expect(result.state.dateOverrides, isEmpty);
    });

    test('save then load round-trips state', () async {
      final storage = AppStorage();
      final state = AppState(
        visits: [
          CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
        ],
        booked: const {'Suhail|TIR-TCR|2026-12-03': true},
        dateOverrides: const {'Suhail|TIR-TCR|2026-12-03': '2026-12-02'},
      );

      await storage.save(state);
      final loaded = await storage.load();

      expect(loaded.status, LoadStatus.loaded);
      expect(loaded.state.visits.length, 1);
      expect(loaded.state.visits.single.doctor, 'Suhail');
      expect(loaded.state.booked['Suhail|TIR-TCR|2026-12-03'], isTrue);
      expect(loaded.state.dateOverrides['Suhail|TIR-TCR|2026-12-03'], '2026-12-02');
    });

    test('corrupt data remains available for recovery', () async {
      SharedPreferences.setMockInitialValues({kStorageKey: '{not-json'});
      final storage = AppStorage();
      final result = await storage.load();

      expect(result.status, LoadStatus.corrupt);
      expect(result.state.visits, isEmpty);
      expect(result.rawBackup, '{not-json');
    });

    test('importJson/exportJson round-trips', () async {
      final storage = AppStorage();
      final state = AppState(
        visits: [
          CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
        ],
        booked: const {'Tahsin|TIR-TVC|2026-12-21': true},
        dateOverrides: const {},
      );

      final json = storage.exportJson(state);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['schemaVersion'], kSchemaVersion);

      final imported = storage.importJson(json);
      expect(imported.visits.single.doctor, 'Tahsin');
      expect(imported.booked['Tahsin|TIR-TVC|2026-12-21'], isTrue);
    });

    test('loads old-format data and normalizes keys', () async {
      final oldPayload = jsonEncode({
        'visits': [
          {'doctor': '  suhail ', 'date': '2026-12-03T00:00:00.000', 'city': 'thrissur'},
        ],
        'booked': {'  suhail |TIR-TCR|2026-12-03T00:00:00.000': true},
        'dates': {'  suhail |TIR-TCR|2026-12-03T00:00:00.000': '2026-12-02T00:00:00.000'},
      });
      SharedPreferences.setMockInitialValues({kStorageKey: oldPayload});

      final storage = AppStorage();
      final result = await storage.load();

      expect(result.status, LoadStatus.loaded);
      expect(result.state.visits.single.doctor, 'Suhail');
      expect(result.state.booked['Suhail|TIR-TCR|2026-12-03'], isTrue);
      expect(result.state.dateOverrides['Suhail|TIR-TCR|2026-12-03'], '2026-12-02');
    });
  });
}
