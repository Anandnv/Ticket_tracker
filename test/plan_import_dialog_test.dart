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

  testWidgets('invalid text displays an error and can be corrected',
      (tester) async {
    await tester.pumpWidget(testApp());
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a tour plan');
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not find a heading'), findsOneWidget);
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
