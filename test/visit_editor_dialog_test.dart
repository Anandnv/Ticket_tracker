import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/visit_editor_dialog.dart';

void main() {
  Widget testApp({CampVisit? initial, void Function(CampVisit?)? onResult}) =>
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showDialog<CampVisit>(
                  context: context,
                  builder: (_) => VisitEditorDialog(initial: initial),
                );
                onResult?.call(result);
              },
              child: const Text('Open visit editor'),
            ),
          ),
        ),
      );

  testWidgets('adds and normalizes a doctor without a route lifecycle error',
      (tester) async {
    CampVisit? result;
    await tester.pumpWidget(testApp(onResult: (visit) => result = visit));
    await tester.tap(find.text('Open visit editor'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Dr. Anand');
    await tester.enterText(find.byType(TextField).at(2), 'Kozhikode');
    await tester.tap(find.text('Save visit'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(result?.doctor, 'Anand');
    expect(result?.city, CampCity.custom);
    expect(result?.travelFrom, 'TIR');
    expect(result?.placeLabel, 'Kozhikode');
    expect(result?.includeReturn, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adds a return and rejects identical From and To', (tester) async {
    CampVisit? result;
    await tester.pumpWidget(testApp(onResult: (visit) => result = visit));
    await tester.tap(find.text('Open visit editor'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Anand');
    await tester.enterText(find.byType(TextField).at(1), 'TIR');
    await tester.enterText(find.byType(TextField).at(2), 'TIR');
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();
    expect(find.text('From and To locations must be different.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), 'CLT');
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();
    expect(result?.travelFrom, 'TIR');
    expect(result?.placeLabel, 'CLT');
    expect(result?.includeReturn, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing a manual visit preserves its route and return choice',
      (tester) async {
    CampVisit? result;
    await tester.pumpWidget(testApp(
      initial: CampVisit(
        doctor: 'Anand', date: DateTime(2026, 12, 13), city: CampCity.custom,
        travelFrom: 'TIR', customPlace: 'Kozhikode', includeReturn: true,
      ),
      onResult: (visit) => result = visit,
    ));
    await tester.tap(find.text('Open visit editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();
    expect(result?.travelFrom, 'TIR');
    expect(result?.placeLabel, 'Kozhikode');
    expect(result?.includeReturn, isTrue);
    expect(result?.date, DateTime(2026, 12, 13));
    expect(tester.takeException(), isNull);
  });

  testWidgets('preserves an existing visit date while editing', (tester) async {
    CampVisit? result;
    await tester.pumpWidget(testApp(
      initial: CampVisit(
        doctor: 'Anand',
        date: DateTime(2026, 12, 13),
        city: CampCity.trivandrum,
      ),
      onResult: (visit) => result = visit,
    ));
    await tester.tap(find.text('Open visit editor'));
    await tester.pumpAndSettle();
    expect(find.text('Trivandrum (TVC)'), findsOneWidget);
    await tester.tap(find.text('Save visit'));
    await tester.pumpAndSettle();

    expect(result?.doctor, 'Anand');
    expect(result?.date, DateTime(2026, 12, 13));
    expect(result?.city, CampCity.trivandrum);
    expect(tester.takeException(), isNull);
  });

  testWidgets('can select a date and cancel without lifecycle errors',
      (tester) async {
    await tester.pumpWidget(testApp(
      initial: CampVisit(
        doctor: 'Anand',
        date: DateTime(2026, 12, 13),
        city: CampCity.thrissur,
      ),
    ));
    await tester.tap(find.text('Open visit editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('14').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('14 Dec 2026'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
