import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/travel_plan_panel.dart';

Finder navigationLabel(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Finder overviewList() => find.ancestor(
      of: find.text('MONTHLY TRAVEL PLAN'),
      matching: find.byType(ListView),
    );

Finder overviewButton(String label) => find.descendant(
      of: overviewList(),
      matching: find.text(label),
    );

Finder overviewScrollable() => find.descendant(
      of: overviewList(),
      matching: find.byType(Scrollable),
    );

Finder dashboardScrollable() => find.descendant(
      of: find.byType(TravelPlanPanel),
      matching: find.byType(Scrollable),
    );

Future<void> reveal(WidgetTester tester, Finder target, Finder scrollable) async {
  expect(scrollable, findsOneWidget);
  await tester.scrollUntilVisible(target, 150, scrollable: scrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> openClearPlan(WidgetTester tester) async {
  await tester.tap(find.byTooltip('More actions'));
  await tester.pumpAndSettle();
  final sheet = find.byType(BottomSheet);
  final target = find.descendant(of: sheet, matching: find.text('Clear plan'));
  final scrollable = find.descendant(of: sheet, matching: find.byType(Scrollable));
  await reveal(tester, target, scrollable);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder clearPlanConfirmation() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Clear plan'),
    );
