import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:karunya_camp_travel/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('fresh install starts without visits or tickets', (tester) async {
    await tester.pumpWidget(const KarunyaTravelApp());
    await tester.pumpAndSettle();

    expect(find.text('MONTHLY TRAVEL PLAN'), findsOneWidget);
    expect(find.text('No plan loaded'), findsOneWidget);
    expect(find.text('No tickets yet'), findsOneWidget);
    expect(find.text('December 2026'), findsNothing);

    await tester.tap(find.text('Tour plan').last);
    await tester.pumpAndSettle();
    expect(find.text('No visits yet'), findsOneWidget);

    await tester.tap(find.text('Tickets').last);
    await tester.pumpAndSettle();
    expect(find.text('No tickets in this view'), findsOneWidget);
  });

  testWidgets('saved data is preserved on launch and unless reset is confirmed', (tester) async {
    final existing = AppState(
      visits: [CampVisit(doctor: 'Asha', date: DateTime(2026, 12, 3), city: CampCity.thrissur)],
      booked: const {'Asha|TIR-TCR|2026-12-03': true},
      dateOverrides: const {'Asha|TIR-TCR|2026-12-03': '2026-12-02'},
    );
    final storage = AppStorage();
    await storage.save(existing);
    await tester.pumpWidget(const KarunyaTravelApp());
    await tester.pumpAndSettle();

    expect(find.text('December 2026'), findsOneWidget);
    Future<void> openClear() async {
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Clear plan'));
      await tester.tap(find.text('Clear plan'));
      await tester.pumpAndSettle();
    }

    await openClear();
    expect(find.text('Clear the current plan?'), findsOneWidget);
    expect(find.textContaining('any cloud plan will NOT be cleared'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    var saved = await storage.load();
    expect(saved.state.visits, hasLength(1));
    expect(saved.state.booked, isNotEmpty);
    expect(saved.state.dateOverrides, isNotEmpty);

    await openClear();
    await tester.tap(find.text('Clear plan').last);
    await tester.pumpAndSettle();
    saved = await storage.load();
    expect(saved.status, LoadStatus.loaded);
    expect(saved.state.visits, isEmpty);
    expect(saved.state.booked, isEmpty);
    expect(saved.state.dateOverrides, isEmpty);
    expect(find.text('No plan loaded'), findsOneWidget);
  });
}
