import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/widget_helpers.dart';

void main() {
  const reviewKey = ValueKey('plan-import-review');
  const choiceKey = ValueKey('plan-import-choice');
  const keepKey = ValueKey('plan-import-keep');
  const replaceKey = ValueKey('plan-import-replace');
  const backKey = ValueKey('plan-import-back');

  CampVisit visit(String doctor, int month, int day, CampCity city,
          {String? originalLocation, int year = 2026}) =>
      CampVisit(
        doctor: doctor,
        date: DateTime(year, month, day),
        city: city,
        originalLocation: originalLocation,
      );

  Future<void> launch(WidgetTester tester, [AppState? state]) async {
    if (state != null) await AppStorage().save(state);
    await tester.pumpWidget(const KarunyaTravelApp());
    await tester.pumpAndSettle();
  }

  Future<void> review(WidgetTester tester, String text) async {
    await tester.tap(find.byTooltip('Import tour plan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.byKey(reviewKey), findsOneWidget);
    expect(find.byKey(choiceKey), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
  }

  Future<void> choose(WidgetTester tester) async {
    await tester.tap(find.text('Use this plan'));
    await tester.pumpAndSettle();
    expect(find.byKey(choiceKey), findsOneWidget);
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('empty plans apply directly after review and the overview says Import plan', (tester) async {
    await launch(tester);
    expect(overviewButton('Import plan'), findsOneWidget);
    expect(overviewButton('Import / replace plan'), findsNothing);
    await review(tester, 'December 3 2026 Thrissur - Dr. Suhail');
    await tester.tap(find.text('Use this plan'));
    await tester.pumpAndSettle();

    expect(find.byKey(choiceKey), findsNothing);
    final saved = (await AppStorage().load()).state;
    expect(saved.visits, hasLength(1));
    expect(saved.visits.single.doctor, 'Suhail');
    expect(saved.visits.single.city, CampCity.thrissur);
  });

  testWidgets('Keep retains all months and same-month visits, skipping exact duplicates', (tester) async {
    final old = [
      visit('Suhail', 10, 1, CampCity.thrissur),
      visit('Suhail', 12, 3, CampCity.thrissur, originalLocation: 'old copy'),
      visit('Tahsin', 1, 7, CampCity.trivandrum, year: 2027),
    ];
    await launch(tester, AppState(visits: old, booked: const {}, dateOverrides: const {}));
    await review(tester, '''
December 2026
Thrissur:
December 3 - Dr. Suhail
December 5 - Dr. Tahsin
''');
    await choose(tester);

    expect(find.textContaining('You have 3 visits. This import contains 2 visits.'), findsOneWidget);
    expect(find.textContaining('Adds 1 visit.'), findsOneWidget);
    expect(find.textContaining('1 duplicate visit already exists'), findsOneWidget);
    expect(tester.widget(find.byKey(keepKey)), isA<FilledButton>());
    expect(tester.widget(find.byKey(replaceKey)), isA<OutlinedButton>());
    expect(find.textContaining('3 existing visits will be removed across all months'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);

    await tester.tap(find.byKey(keepKey));
    await tester.pumpAndSettle();
    final saved = (await AppStorage().load()).state;
    expect(saved.visits, hasLength(4));
    expect(saved.visits.where((v) => v.date.month == 10), hasLength(1));
    expect(saved.visits.where((v) => v.date.month == 1), hasLength(1));
    expect(saved.visits.where((v) => v.date.month == 12), hasLength(2));
    expect(saved.visits.firstWhere((v) => v.date.day == 3 && v.date.month == 12).originalLocation, 'old copy');
    expect(saved.visits.any((v) => v.doctor == 'Tahsin' && v.date.day == 5), isTrue);
  });

  testWidgets('Replace removes visits from every month and warns about tickets', (tester) async {
    final old = [
      visit('Suhail', 10, 1, CampCity.thrissur),
      visit('Suhail', 12, 3, CampCity.thrissur),
      visit('Tahsin', 1, 7, CampCity.trivandrum, year: 2027),
    ];
    const id = 'Suhail|TIR-TCR|2026-12-03';
    await launch(tester, AppState(visits: old, booked: const {id: true}, dateOverrides: const {id: '2026-12-02'}));
    await review(tester, 'December 5 2026 Thrissur - Dr. Suhail');
    await choose(tester);

    expect(find.textContaining('3 existing visits will be removed across all months'), findsOneWidget);
    expect(find.textContaining('1 booked ticket mark and 1 edited ticket date'), findsOneWidget);
    final replace = tester.widget<OutlinedButton>(find.byKey(replaceKey));
    final colors = Theme.of(tester.element(find.byKey(replaceKey))).colorScheme;
    expect(replace.style?.foregroundColor?.resolve({}), colors.error);

    await tester.ensureVisible(find.byKey(replaceKey));
    await tester.tap(find.byKey(replaceKey));
    await tester.pumpAndSettle();
    final saved = (await AppStorage().load()).state;
    expect(saved.visits, hasLength(1));
    expect(saved.visits.single.date, DateTime(2026, 12, 5));
    expect(saved.booked, isEmpty);
    expect(saved.dateOverrides, isEmpty);
  });

  testWidgets('Go back returns to review and dismissal applies nothing', (tester) async {
    final old = visit('Suhail', 12, 3, CampCity.thrissur);
    const id = 'Suhail|TIR-TCR|2026-12-03';
    await launch(tester, AppState(visits: [old], booked: const {id: true}, dateOverrides: const {id: '2026-12-02'}));
    await review(tester, 'December 5 2026 Thrissur - Dr. Tahsin');
    await choose(tester);
    await tester.tap(find.byKey(backKey));
    await tester.pumpAndSettle();

    expect(find.byKey(reviewKey), findsOneWidget);
    expect(find.byKey(choiceKey), findsNothing);
    expect(find.text('Use this plan'), findsOneWidget);
    var saved = (await AppStorage().load()).state;
    expect(saved.visits, [old]);
    expect(saved.booked, {id: true});
    expect(saved.dateOverrides, {id: '2026-12-02'});

    await choose(tester);
    await dismiss(tester);
    expect(find.byKey(choiceKey), findsNothing);
    expect(find.byKey(reviewKey), findsNothing);
    saved = (await AppStorage().load()).state;
    expect(saved.visits, [old]);
    expect(saved.booked, {id: true});
    expect(saved.dateOverrides, {id: '2026-12-02'});
  });

  testWidgets('dismissing review never opens a choice or changes data', (tester) async {
    final old = visit('Suhail', 12, 3, CampCity.thrissur);
    await launch(tester, AppState(visits: [old], booked: const {}, dateOverrides: const {}));
    await review(tester, 'December 5 2026 Thrissur - Dr. Tahsin');
    await dismiss(tester);

    expect(find.byKey(choiceKey), findsNothing);
    expect(find.byKey(reviewKey), findsNothing);
    expect((await AppStorage().load()).state.visits, [old]);
  });

  testWidgets('same doctor and date in different places is warned about and both are kept', (tester) async {
    final old = visit('Suhail', 12, 3, CampCity.thrissur);
    await launch(tester, AppState(visits: [old], booked: const {}, dateOverrides: const {}));
    await review(tester, 'December 3 2026 TVM - Dr. Suhail');
    await choose(tester);

    expect(find.text('Different places on the same day'), findsOneWidget);
    expect(find.textContaining('Dr. Suhail · 3 Dec 2026: Thrissur and Trivandrum'), findsOneWidget);
    await tester.tap(find.byKey(keepKey));
    await tester.pumpAndSettle();

    final saved = (await AppStorage().load()).state;
    expect(saved.visits, hasLength(2));
    expect(saved.visits.map((v) => v.city).toSet(), {CampCity.thrissur, CampCity.trivandrum});
  });

  testWidgets('Keep warns before dropping a booked ticket and preserves still-valid ticket dates', (tester) async {
    final old = visit('Suhail', 12, 3, CampCity.thrissur);
    const outbound = 'Suhail|TIR-TCR|2026-12-03';
    const removed = 'Suhail|TCR-TIR|2026-12-03';
    await launch(tester, AppState(
      visits: [old],
      booked: const {outbound: true, removed: true},
      dateOverrides: const {outbound: '2026-12-01', removed: '2026-12-02'},
    ));
    await review(tester, 'December 4 2026 TVM - Dr. Suhail');
    await choose(tester);

    expect(find.textContaining('1 booked ticket mark and 1 edited ticket date'), findsWidgets);
    await tester.tap(find.byKey(keepKey));
    await tester.pumpAndSettle();

    final saved = (await AppStorage().load()).state;
    expect(saved.visits, hasLength(2));
    expect(saved.booked, {outbound: true});
    expect(saved.dateOverrides, {outbound: '2026-12-01'});
    expect(saved.booked.containsKey(removed), isFalse);
  });
}
