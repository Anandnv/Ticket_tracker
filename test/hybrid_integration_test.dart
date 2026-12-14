import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/main.dart';
import 'package:karunya_camp_travel/travel_ai.dart';
import 'package:karunya_camp_travel/travel_engine.dart';
import 'package:karunya_camp_travel/travel_plan_panel.dart';
import 'package:karunya_camp_travel/travel_repository.dart';
import 'package:karunya_camp_travel/travel_resolution.dart';
import 'package:karunya_camp_travel/travel_validation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/widget_helpers.dart';

class _Ai implements TravelAiClient {
  _Ai({this.fail = false, this.available = true});
  final bool fail;
  bool available;
  Object? reviewResponse;
  int reviews = 0;
  @override
  bool get isAvailable => available;
  @override
  Future<Object?> understand(Map<String, dynamic> payload) async => {'campaigns': [], 'warnings': []};
  @override
  Future<Object?> review(Map<String, dynamic> payload) async {
    reviews++;
    if (fail) throw StateError('offline');
    return reviewResponse ?? {'status': 'passed', 'issues': []};
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('visit equality and hash agree for confirmed IDs and normalized names', () {
    final legacy = CampVisit(doctor: 'Musthafa', date: DateTime(2026, 12, 3), city: CampCity.thrissur);
    final confirmed = CampVisit(doctor: 'Dr. MUSTHAFA', doctorId: 'doctor:musthafa', date: DateTime(2026, 12, 3), city: CampCity.thrissur);
    expect(legacy, confirmed);
    expect(legacy.hashCode, confirmed.hashCode);
    final distinct = CampVisit(doctor: 'Musthafa', doctorId: 'doctor:another', date: DateTime(2026, 12, 3), city: CampCity.thrissur);
    expect(legacy == distinct, isFalse);
    expect({legacy, confirmed, distinct}, hasLength(2));
    final a = CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.custom, customPlace: 'Place', travelFrom: 'TIR', originalLocation: 'Place', stationCode: 'CLT', locationStatus: CampaignLocationStatus.verified);
    final b = CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.custom, customPlace: 'Place', travelFrom: 'TIR', originalLocation: 'Place', stationCode: 'ERS', locationStatus: CampaignLocationStatus.verified);
    expect(a == b, isFalse);
  });

  test('local parser supports ISO dates, full doctor names and trailing unknown places', () {
    final draft = analyzeTourPlan('2026-12-10 - Dr. John Smith - Mystery Hospital');
    expect(draft.entries.single.day, 10);
    expect(draft.entries.single.month, 12);
    expect(draft.entries.single.year, 2026);
    expect(draft.entries.single.doctor, 'John Smith');
    expect(draft.entries.single.originalLocation, 'Mystery Hospital');
    expect(draft.needsLocations, isTrue);
  });

  test('explicit weekday mismatch warns without changing the supplied date', () {
    final draft = analyzeTourPlan('December 2026\nThrissur\nWednesday, 3 December 2026 - Dr. Suhail');
    expect(draft.entries.single.city, CampCity.thrissur);
    expect(draft.entries.single.sourceWeekday, 'Wednesday');
    final result = draft.resolve();
    expect(result.visits.single.date, DateTime(2026, 12, 3));
    expect(result.warnings.single, contains('Thursday is correct'));
    expect(weekdayForDate('December 2026\nWednesday, 3 December - Dr. Suhail', '2026-12-03'), 'Wednesday');
  });

  test('exact Kerala codes and names take priority over dictionary aliases', () {
    const resolver = LocationResolver(aliases: [LocationAlias(alias: 'TCR', location: 'Kozhikode', stationCode: 'CLT', status: CampaignLocationStatus.verified)]);
    expect(resolver.resolve('TCR').stationCode, 'TCR');
    expect(resolver.resolve('Thrissur').stationCode, 'TCR');
    expect(const DoctorResolver(doctors: defaultDoctors).resolve('Suh').candidates.single.id, 'doctor:suhail');
  });

  test('confirmed aliases persist locally, can be edited and removed', () async {
    final repository = TravelAliasRepository();
    await repository.saveDoctor(const DoctorRecord(id: 'doctor:john', name: 'John'));
    await repository.saveLocation(const LocationAlias(alias: 'Kochi', location: 'Ernakulam Junction', stationCode: 'ERS', status: CampaignLocationStatus.verified));
    await repository.saveDoctorAlias(const DoctorAlias(alias: 'J', doctorId: 'doctor:john'));
    var snapshot = await repository.load();
    expect(snapshot.doctors.any((d) => d.id == 'doctor:john'), isTrue);
    expect(snapshot.locationAliases.single.stationCode, 'ERS');
    expect(snapshot.doctorAliases.single.doctorId, 'doctor:john');
    await repository.saveLocation(const LocationAlias(alias: 'Kochi', location: 'Ernakulam Town', stationCode: 'ERN', status: CampaignLocationStatus.verified));
    await repository.removeDoctorAlias('J');
    snapshot = await repository.load();
    expect(snapshot.locationAliases.single.stationCode, 'ERN');
    expect(snapshot.doctorAliases, isEmpty);
    await repository.removeLocation('Kochi');
    expect((await repository.load()).locationAliases, isEmpty);
    await expectLater(repository.saveDoctorAlias(const DoctorAlias(alias: 'Invalid', doctorId: 'doctor:missing')), throwsFormatException);
  });

  test('concurrent alias writes preserve every confirmed record', () async {
    final repository = TravelAliasRepository();
    await Future.wait([
      repository.saveDoctor(const DoctorRecord(id: 'doctor:one', name: 'One')),
      repository.saveDoctor(const DoctorRecord(id: 'doctor:two', name: 'Two')),
      repository.saveLocation(const LocationAlias(alias: 'Kochi', location: 'Ernakulam Junction', stationCode: 'ERS', status: CampaignLocationStatus.verified)),
      repository.saveLocation(const LocationAlias(alias: 'Calicut alias', location: 'Kozhikode', stationCode: 'CLT', status: CampaignLocationStatus.verified)),
    ]);
    final snapshot = await repository.load();
    expect(snapshot.doctors.where((d) => d.id == 'doctor:one' || d.id == 'doctor:two'), hasLength(2));
    expect(snapshot.locationAliases, hasLength(2));
  });

  test('invalid calendar overrides are not silently normalized', () {
    expect(parseCalendarDate('2026-02-31'), isNull);
    expect(parseCalendarDate('2026-02-28T10:30:00Z'), DateTime(2026, 2, 28));
    final visits = [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)];
    final overrides = {'Suhail|TCR-TIR|2026-12-03': '2026-02-31'};
    final plan = const TravelEngine().generate(visits, dateOverrides: overrides);
    expect(plan.journeys.last.date, DateTime(2026, 12, 3));
    expect(const TravelValidator().validate(plan, dateOverrides: overrides).hasErrors, isTrue);
  });

  test('copy routes contains grouped routes and no validation or AI messages', () {
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final text = formatTravelRoutes(plan, defaultDoctors);
    expect(text, contains('TIR -> TCR'));
    expect(text, contains('TCR -> TIR'));
    expect(text, contains('Dr. Suhail'));
    expect(text, isNot(contains('Automatic validation')));
    expect(text, isNot(contains('AI review')));
  });

  testWidgets('dashboard shows exact fallback only after successful automatic validation', (tester) async {
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TravelPlanPanel(plan: plan, validation: validation, doctors: defaultDoctors,
      aiBusy: false, autoReview: true, aiResult: const AiReviewResult(status: 'unavailable'), onGenerate: () {}, onVerify: () {}, onIssues: () {}, onCorrections: () {}, onRegenerate: () {}, onCopy: () {}, onAutoReview: (_) {}))));
    expect(find.text('Automatic Validation: PASSED'), findsOneWidget);
    expect(find.text('Travel plan generated successfully. Automatic validation completed. AI review currently unavailable.'), findsOneWidget);
  });

  testWidgets('dashboard shows a safe quota reason without replacing validation', (tester) async {
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TravelPlanPanel(plan: plan, validation: validation, doctors: defaultDoctors,
      aiBusy: false, autoReview: true, aiResult: const AiReviewResult(status: 'unavailable', reason: AiUnavailableReason.quota), onGenerate: () {}, onVerify: () {}, onIssues: () {}, onCorrections: () {}, onRegenerate: () {}, onCopy: () {}, onAutoReview: (_) {}))));
    expect(find.text('Automatic Validation: PASSED'), findsOneWidget);
    expect(find.text(AiUnavailableReason.quota.message), findsOneWidget);
  });

  testWidgets('Review Issues explains when AI has not run', (tester) async {
    final ai = _Ai();
    await AppStorage().save(AppState(visits: [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.thrissur)], booked: const {}, dateOverrides: const {}));
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(navigationLabel('Travel plan'));
    await tester.pumpAndSettle();
    final issues = find.text('Review Issues');
    await reveal(tester, issues, dashboardScrollable());
    await tester.tap(issues);
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('AI review has not run. Tap Verify with AI on the Travel plan screen.')), findsOneWidget);
    expect(ai.reviews, 0);
  });

  testWidgets('manual AI verification retries and shows a conflict suggestion', (tester) async {
    final ai = _Ai();
    await AppStorage().save(AppState(visits: [
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.thrissur),
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.trivandrum),
    ], booked: const {}, dateOverrides: const {}));
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(navigationLabel('Travel plan'));
    await tester.pumpAndSettle();
    final verify = find.text('Verify with AI');
    await reveal(tester, verify, dashboardScrollable());
    await tester.tap(verify);
    await tester.pumpAndSettle();

    expect(ai.reviews, 1);
    expect(find.text('Automatic Validation: FAILED'), findsOneWidget);
    expect(find.text('AI Review: COMPLETED (warning)'), findsOneWidget);
    expect(find.textContaining('AI returned no additional suggestions'), findsOneWidget);
    final issues = find.text('Review Issues');
    await reveal(tester, issues, dashboardScrollable());
    await tester.tap(issues);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('Doctor has conflicting campaign locations')), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('Confirm the doctor’s location and date before booking.')), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('AI returned no additional suggestions')), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    ai.reviewResponse = {'status': 'warning', 'issues': [{'type': 'scheduling_conflict', 'doctorId': 'D001', 'date': '2026-12-15', 'description': 'The doctor is listed in two places on the same day.', 'suggestedAction': 'Confirm which location is correct.', 'severity': 'high'}]};
    await reveal(tester, verify, dashboardScrollable());
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(ai.reviews, 2);
    expect(find.text('AI Review: COMPLETED (warning)'), findsOneWidget);
    expect(find.textContaining('1 AI suggestion(s)'), findsOneWidget);
    await reveal(tester, issues, dashboardScrollable());
    await tester.tap(issues);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('The doctor is listed in two places')), findsOneWidget);
  });

  testWidgets('a provider failure shows the unavailable fallback after validation', (tester) async {
    final ai = _Ai(fail: true);
    await AppStorage().save(AppState(visits: [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)], booked: const {}, dateOverrides: const {}));
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(overviewButton('Generate Travel Plan'));
    await tester.pumpAndSettle();
    expect(ai.reviews, 1);
    expect(find.text('Automatic Validation: PASSED'), findsOneWidget);
    expect(find.text('Travel plan generated successfully. Automatic validation completed. AI review currently unavailable.'), findsOneWidget);
  });

  testWidgets('Copy AI diagnostics copies only safe failure fields', (tester) async {
    final ai = _Ai(fail: true);
    await AppStorage().save(AppState(visits: [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)], booked: const {}, dateOverrides: const {}));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(overviewButton('Generate Travel Plan'));
    await tester.pumpAndSettle();
    final button = find.text('Copy AI diagnostics');
    await reveal(tester, button, dashboardScrollable());
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(copied, contains('AI diagnostics'));
    expect(copied, contains('Status: unavailable'));
    expect(copied, contains('Reason: unknown'));
    expect(copied, contains('Code: unknown'));
    expect(copied, contains('Time (UTC):'));
    expect(copied, isNot(contains('Suhail')));
    expect(copied, isNot(contains('offline')));
    expect(find.text('AI diagnostics copied. No keys or plan details are included.'), findsOneWidget);
  });

  testWidgets('signed-out AI explains sign-in and can be retried when available', (tester) async {
    final ai = _Ai(available: false);
    await AppStorage().save(AppState(visits: [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)], booked: const {}, dateOverrides: const {}));
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(overviewButton('Generate Travel Plan'));
    await tester.pumpAndSettle();
    expect(ai.reviews, 0);
    expect(find.text('Sign in to enable AI review.'), findsOneWidget);
    expect(find.descendant(of: find.byType(TravelPlanPanel), matching: find.text('Sign in')), findsOneWidget);
    ai.available = true;
    await tester.tap(find.text('Verify with AI'));
    await tester.pumpAndSettle();
    expect(ai.reviews, 1);
    expect(find.text('AI Review: COMPLETED (passed)'), findsOneWidget);
    expect(find.text('Sign in to enable AI review.'), findsNothing);
  });

  testWidgets('a fresh empty plan does not request AI', (tester) async {
    final ai = _Ai();
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(overviewButton('Generate Travel Plan'));
    await tester.pumpAndSettle();
    expect(ai.reviews, 0);
    final emptyRoutes = find.text('No travel routes yet. Import a tour plan or add visits, then generate the travel plan.');
    await reveal(tester, emptyRoutes, dashboardScrollable());
    expect(emptyRoutes, findsOneWidget);
  });

  testWidgets('navigation and copy reuse AI; clearing removes the dashboard state', (tester) async {
    final ai = _Ai();
    await AppStorage().save(AppState(visits: [CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)], booked: const {}, dateOverrides: const {}));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    await tester.pumpWidget(KarunyaTravelApp(aiClient: ai, reviewCache: MemoryReviewCache()));
    await tester.pumpAndSettle();
    await tester.tap(overviewButton('Generate Travel Plan'));
    await tester.pumpAndSettle();
    expect(ai.reviews, 1);
    await tester.tap(navigationLabel('Tour plan'));
    await tester.pumpAndSettle();
    await tester.tap(navigationLabel('Travel plan'));
    await tester.pumpAndSettle();
    final copy = find.text('Copy All Routes');
    await reveal(tester, copy, dashboardScrollable());
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(ai.reviews, 1);
    await openClearPlan(tester);
    await tester.tap(clearPlanConfirmation());
    await tester.pumpAndSettle();
    await tester.tap(navigationLabel('Travel plan'));
    await tester.pumpAndSettle();
    expect(find.text('AI Review: NOT REQUESTED'), findsOneWidget);
    final emptyRoutes = find.text('No travel routes yet. Import a tour plan or add visits, then generate the travel plan.');
    await reveal(tester, emptyRoutes, dashboardScrollable());
    expect(emptyRoutes, findsOneWidget);
    expect(ai.reviews, 1);
  });
}
