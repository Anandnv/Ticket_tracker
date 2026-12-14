import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/plan_import_dialog.dart';
import 'package:karunya_camp_travel/plan_parser.dart';

import 'fixtures/october_plan.dart';

void main() {
  Widget testApp() => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final parsed = await showDialog<PlanParseResult>(
                  context: context,
                  builder: (_) => const PlanImportDialog(),
                );
                if (!context.mounted || parsed == null) return;
                await showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text('Review ${parsed.visits.length} doctor visits'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close review'),
                      ),
                    ],
                  ),
                );
              },
              child: const Text('Open import'),
            ),
          ),
        ),
      );

  testWidgets('cancel keeps the controller alive through the closing route',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Draft plan');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Import monthly tour plan'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review opens while the import route is closing', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '''
VISIT DECEMBER 2026
Thrissur:
Visit #1: December 3 (Thursday) - Dr. Suhail
''');
    await tester.tap(find.text('Review import'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Review 1 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close review'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the original WhatsApp plan with dashless days opens review',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '''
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
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.text('Review 7 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the supplied October plan opens the 19-visit review',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), octoberPlan);
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.text('Review 19 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks for a missing year and each missing visit location',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '''
October 1 - Dr. Tahsin and Dr. Musthafa
''');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.text('Complete import details'), findsOneWidget);
    expect(find.byKey(const ValueKey('import-year')), findsOneWidget);
    expect(find.byKey(const ValueKey('import-location-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('import-location-1')), findsOneWidget);
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Choose a year'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('import-year')), '2026');
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Choose a location'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('import-location-0')));
    await tester.tap(find.byKey(const ValueKey('import-location-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thrissur').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('import-location-1')));
    await tester.tap(find.byKey(const ValueKey('import-location-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trivandrum / TVM').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();

    expect(find.text('Review 2 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks for a month if a date contains only a day', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '''
2026
TVM:
Visit #1: 13 - Dr. Anand
''');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('import-month')), findsOneWidget);
    expect(find.byKey(const ValueKey('import-year')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('import-month')));
    await tester.pumpAndSettle();
    // The dropdown menu is scrollable and may not build December until it is
    // brought into view (depending on the test window and Flutter version).
    await tester.scrollUntilVisible(
      find.text('December'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('December').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();
    expect(find.text('Review 1 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accepts a custom missing location with an explicit route',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'December 13 2026 - Dr. Anand');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('import-location-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other location').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('import-from-0')), 'TIR');
    await tester.enterText(find.byKey(const ValueKey('import-to-0')), 'Kochi');
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Continue to review'));
    await tester.pumpAndSettle();
    expect(find.text('Review 1 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid text displays an error and can be corrected',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a tour plan');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No visits found'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '''
VISIT DECEMBER 2026
TVM:
Visit #1: December 4 (Friday) - Dr. Suhail
''');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.text('Review 1 doctor visits'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
