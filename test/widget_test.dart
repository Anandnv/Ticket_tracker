
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:karunya_camp_travel/main.dart';

void main() {
  setUp(() {
    // Mock local storage for testing.
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Karunya Travel Desk launches successfully',
      (WidgetTester tester) async {
    // Launch the actual application.
    await tester.pumpWidget(const KarunyaTravelApp());

    // Wait for local data loading.
    await tester.pumpAndSettle();

    // Verify the dashboard.
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('MONTHLY TRAVEL PLAN'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);

    // Verify navigation tabs.
    expect(find.text('Tickets'), findsOneWidget);
    expect(find.text('Tour plan'), findsOneWidget);
  });

  testWidgets('Tour plan displays sample doctor visits',
      (WidgetTester tester) async {
    await tester.pumpWidget(const KarunyaTravelApp());
    await tester.pumpAndSettle();

    // Navigate to Tour plan.
    await tester.tap(find.text('Tour plan').last);
    await tester.pumpAndSettle();

    // Verify sample doctors.
    expect(find.text('Dr. Suhail'), findsWidgets);
    expect(find.text('Dr. Tahsin'), findsWidgets);
    expect(find.text('Dr. Musafir'), findsWidgets);
  });

  testWidgets('Ticket checklist opens successfully',
      (WidgetTester tester) async {
    await tester.pumpWidget(const KarunyaTravelApp());
    await tester.pumpAndSettle();

    // Navigate to Tickets.
    await tester.tap(find.text('Tickets').last);
    await tester.pumpAndSettle();

    // Verify ticket checklist.
    expect(find.textContaining('pending'), findsWidgets);
    expect(find.text('PENDING'), findsWidgets);
  });
}
