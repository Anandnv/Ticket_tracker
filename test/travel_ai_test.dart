import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/travel_ai.dart';
import 'package:karunya_camp_travel/travel_ai_supabase.dart';
import 'package:karunya_camp_travel/travel_engine.dart';
import 'package:karunya_camp_travel/travel_resolution.dart';
import 'package:karunya_camp_travel/travel_validation.dart';

class FakeAi implements TravelAiClient {
  FakeAi({this.understanding, this.reviewResponse, this.fail = false, this.available = true, this.reviewError});
  Object? understanding;
  Object? reviewResponse;
  bool fail;
  bool available;
  Object? reviewError;
  int understandCalls = 0;
  int reviewCalls = 0;
  @override
  bool get isAvailable => available;
  @override
  Future<Object?> understand(Map<String, dynamic> payload) async {
    understandCalls++;
    if (fail) throw StateError('offline');
    return understanding;
  }
  @override
  Future<Object?> review(Map<String, dynamic> payload) async {
    reviewCalls++;
    if (fail) throw StateError('offline');
    if (reviewError != null) throw reviewError!;
    return reviewResponse ?? {'status': 'passed', 'issues': []};
  }
}

Map<String, dynamic> campaign({String date = '2026-12-10', String location = 'Thrisur', String? code = 'TCR', String doctor = 'Dr. Tahsin', List<Map<String, dynamic>>? matches}) => {
  'date': date, 'originalLocation': location, 'suggestedLocation': location == 'Thrisur' ? 'Thrissur' : location,
  if (code != null) 'suggestedStationCode': code, 'doctorNames': [doctor], 'requiresReview': false,
  if (matches != null) 'doctorMatches': matches,
};

void main() {
  const text = 'December 10 2026 Thrisur - Dr. Tahsin';
  const service = HybridImportService(doctors: defaultDoctors);

  test('AI incorrect station code is ignored and original location preserved', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(location: 'Mystery Hospital', code: 'ZZZ')], 'warnings': []});
    final draft = await service.understand(text, ai);
    expect(draft.entries.single.locationResolution?.stationCode, isNull);
    expect(draft.entries.single.originalLocation, 'Mystery Hospital');
    expect(draft.warnings.any((w) => w.contains('unverified')), isTrue);
  });

  test('AI incorrect doctor match never merges an identity', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(doctor: 'Dr. Mustafa', matches: [{'name': 'Dr. Mustafa', 'doctorId': 'doctor:invented'}])], 'warnings': []});
    final draft = await service.understand(text, ai);
    expect(draft.entries.single.doctorId, isNull);
    expect(draft.entries.single.doctorNeedsReview, isTrue);
    expect(draft.warnings.any((w) => w.contains('unknown doctor ID')), isTrue);
  });

  test('AI failure and invalid JSON are explicit and never mutate campaigns', () async {
    final offline = FakeAi(fail: true);
    await expectLater(service.understand(text, offline), throwsStateError);
    final invalid = FakeAi(understanding: 'not-json');
    await expectLater(service.understand(text, invalid), throwsFormatException);
    final invalidDate = FakeAi(understanding: {'campaigns': [campaign(date: '2026-02-31')], 'warnings': []});
    await expectLater(service.understand(text, invalidDate), throwsFormatException);
  });

  test('ambiguous city needs confirmation even with a valid AI suggestion', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(location: 'Kochi', code: 'ERS')], 'warnings': []});
    final draft = await service.understand(text, ai);
    expect(draft.entries.single.locationResolution?.candidates.toSet(), {'ERS', 'ERN'});
    expect(draft.entries.single.locationResolution?.requiresReview, isTrue);
  });

  test('misspelled known locations and confirmed aliases resolve without AI guessing', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign()], 'warnings': []});
    final draft = await service.understand(text, ai);
    expect(draft.entries.single.city, CampCity.thrissur);
    final aliases = HybridImportService(doctors: defaultDoctors, locationAliases: const [LocationAlias(alias: 'Kochi', location: 'Ernakulam Junction', stationCode: 'ERS', status: CampaignLocationStatus.verified)], doctorAliases: const [DoctorAlias(alias: 'Mustafa', doctorId: 'doctor:musthafa')]);
    final confirmed = await aliases.understand(text, FakeAi(understanding: {'campaigns': [campaign(location: 'Kochi', code: 'ERN', doctor: 'Mustafa')], 'warnings': []}));
    expect(confirmed.entries.single.locationResolution?.stationCode, 'ERS');
    expect(confirmed.entries.single.doctorId, 'doctor:musthafa');
  });

  test('duplicate AI campaigns are deduplicated and warnings retained', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(), campaign()], 'warnings': []});
    final draft = await service.understand(text, ai);
    final result = draft.resolve();
    expect(result.visits, hasLength(1));
    expect(result.warnings.any((w) => w.contains('Duplicate')), isTrue);
  });

  test('AI date must be evidenced or explicitly confirmed', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(date: '2026-12-11')], 'warnings': []});
    final draft = await service.understand(text, ai);
    expect(draft.entries.single.dateNeedsReview, isTrue);
    expect(() => draft.resolve(), throwsFormatException);
    expect(draft.resolve(confirmedDates: {0: DateTime(2026, 12, 11)}).visits, hasLength(1));
  });

  test('dashless day-only rows are evidence for AI dates and weekdays', () async {
    const schedule = '''
December 2026
TVM:
14 dr.Tahsin
15: dr.Suhail
Visit #1: 16 (Wednesday) dr.Hareesh
''';
    expect(datesInText(schedule), {'2026-12-14', '2026-12-15', '2026-12-16'});
    expect(weekdayForDate(schedule, '2026-12-16'), 'Wednesday');
    final ai = FakeAi(understanding: {'campaigns': [campaign(date: '2026-12-14', location: 'TVM', code: 'TVC')], 'warnings': []});
    final draft = await service.understand(schedule, ai);
    expect(draft.entries.single.dateNeedsReview, isFalse);
    expect(draft.entries.single.city, CampCity.trivandrum);
  });

  test('day-only AI evidence does not reinterpret numeric dates in another month', () {
    expect(datesInText('December 2026\n13-11-26 TVM - Dr. Anand'), {'2026-11-13'});
  });

  test('month and year headings are not treated as days', () {
    for (final heading in ['December 2026', 'DEC 2026 - camp plan', 'December 2026\nTVM:']) {
      expect(datesInText(heading), isEmpty);
    }
    expect(datesInText('December 2026\nDecember 14 2026 - Dr. Anand'), {'2026-12-14'});
    expect(datesInText('December 2026\n14th December 2026 - Dr. Anand'), {'2026-12-14'});
    expect(datesInText('December 20 2026 - Dr. Anand'), {'2026-12-20'});
  });

  test('AI cannot use a heading year as a campaign day', () async {
    final ai = FakeAi(understanding: {'campaigns': [campaign(date: '2026-12-20')], 'warnings': []});
    final draft = await service.understand('December 2026\n14 dr.Tahsin', ai);
    expect(draft.entries.single.dateNeedsReview, isTrue);
    expect(() => draft.resolve(), throwsFormatException);
  });

  test('ISO dates do not also produce numeric day and month fragments', () {
    expect(datesInText('2026-12-10 - Dr. Anand'), {'2026-12-10'});
    expect(datesInText('December 2026\n2026/12/10 - Dr. Anand'), {'2026-12-10'});
    expect(datesInText('2026-11-05 - Dr. Anand'), {'2026-11-05'});
  });

  test('AI review is cached for unchanged inputs and anonymizes all identifiers', () async {
    final ai = FakeAi();
    final cache = MemoryReviewCache();
    final service = AiReviewService(client: ai, cache: cache);
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    final first = await service.review(plan, validation);
    final second = await service.review(plan, validation);
    expect(first.completed, isTrue);
    expect(second.cached, isTrue);
    expect(ai.reviewCalls, 1);
    final payload = anonymizedReviewPayload(plan, validation);
    final encoded = jsonEncode(payload);
    expect(encoded, isNot(contains('Suhail')));
    expect(encoded, isNot(contains('doctor:suhail')));
    expect(encoded, contains('D001'));
    final changed = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.thrissur)]);
    await service.review(changed, const TravelValidator().validate(changed));
    expect(ai.reviewCalls, 2);
  });

  test('manual refresh bypasses a cached empty review and keeps the fresh result', () async {
    final ai = FakeAi();
    final cache = MemoryReviewCache();
    final service = AiReviewService(client: ai, cache: cache);
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);

    final first = await service.review(plan, validation);
    expect(first.cached, isFalse);
    ai.reviewResponse = {'status': 'warning', 'issues': [{'type': 'routing_rule', 'doctorId': 'D001', 'description': 'Check route', 'suggestedAction': 'Review the route', 'severity': 'medium'}]};
    final fresh = await service.review(plan, validation, forceRefresh: true);

    expect(ai.reviewCalls, 2);
    expect(fresh.cached, isFalse);
    expect(fresh.review?.issues.single.description, 'Check route');
    final cached = await service.review(plan, validation);
    expect(cached.cached, isTrue);
    expect(cached.review?.issues.single.description, 'Check route');
  });

  test('an empty AI response is not cached when automatic validation found an error', () async {
    final ai = FakeAi();
    final service = AiReviewService(client: ai, cache: MemoryReviewCache());
    final plan = const TravelEngine().generate([
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.thrissur),
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.trivandrum),
    ]);
    final validation = const TravelValidator().validate(plan);
    expect(validation.schedulingConflicts, 1);
    expect(anonymizedReviewPayload(plan, validation)['rules'], contains(contains('same date')));

    final first = await service.review(plan, validation);
    final second = await service.review(plan, validation);

    expect(first.review?.issues, isEmpty);
    expect(first.review?.status, 'warning');
    expect(second.cached, isFalse);
    expect(ai.reviewCalls, 2);
  });

  test('an old empty cached result is ignored when the plan has an automatic error', () async {
    final ai = FakeAi(reviewResponse: {'status': 'warning', 'issues': [{'type': 'scheduling_conflict', 'description': 'Confirm the conflicting assignment.', 'suggestedAction': 'Confirm the location.', 'severity': 'high'}]});
    final cache = MemoryReviewCache();
    final service = AiReviewService(client: ai, cache: cache);
    final plan = const TravelEngine().generate([
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.thrissur),
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 15), city: CampCity.trivandrum),
    ]);
    final validation = const TravelValidator().validate(plan);
    await cache.put(reviewFingerprint(plan, validation), const AiReview(status: 'passed', issues: []));

    final result = await service.review(plan, validation);

    expect(ai.reviewCalls, 1);
    expect(result.cached, isFalse);
    expect(result.review?.issues.single.type, 'scheduling_conflict');
  });

  test('AI service failure and invalid review JSON are unavailable, not completed', () async {
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    final offline = AiReviewService(client: FakeAi(fail: true), cache: MemoryReviewCache());
    expect((await offline.review(plan, validation)).status, 'unavailable');
    final invalid = AiReviewService(client: FakeAi(reviewResponse: 'not-json'), cache: MemoryReviewCache());
    final invalidResult = await invalid.review(plan, validation);
    expect(invalidResult.status, 'unavailable');
    expect(invalidResult.reason, AiUnavailableReason.invalidResponse);
  });

  test('AI client allows time for a gateway retry and explains transient failures', () {
    final client = SupabaseTravelAiClient(() => null);
    expect(client.timeout, const Duration(seconds: 45));
    expect(AiUnavailableReason.timeout.message, contains('automatic validation still works'));
    expect(AiUnavailableReason.providerUnavailable.message, contains('automatic validation still works'));
    expect(aiFailureFromResponse(503, {'code': 'provider_unavailable'}), AiUnavailableReason.providerUnavailable);
  });

  test('AI explains sign-in and safe gateway errors without exposing raw details', () async {
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    final signedOut = FakeAi(available: false);
    final result = await AiReviewService(client: signedOut, cache: MemoryReviewCache()).review(plan, validation);
    expect(result.reason, AiUnavailableReason.signIn);
    expect(result.message, 'Sign in to enable AI review.');
    expect(signedOut.reviewCalls, 0);
    final quota = await AiReviewService(client: FakeAi(reviewError: const TravelAiException(AiUnavailableReason.quota)), cache: MemoryReviewCache()).review(plan, validation);
    expect(quota.reason, AiUnavailableReason.quota);
    expect(quota.message, contains('free quota'));
    expect(aiFailureFromResponse(503, {'code': 'provider_auth', 'error': 'private upstream key'}), AiUnavailableReason.providerAuth);
    expect(aiFailureFromResponse(503, {'code': 'provider_model'}), AiUnavailableReason.providerModel);
    expect(aiFailureFromResponse(503, {'code': 'provider'}), AiUnavailableReason.providerError);
    expect(aiFailureFromResponse(503, {'code': 'not_configured'}), AiUnavailableReason.notConfigured);
    expect(aiFailureFromResponse(504, {'code': 'timeout'}), AiUnavailableReason.timeout);
    expect(aiFailureFromResponse(401, {'message': 'Invalid JWT'}), AiUnavailableReason.sessionExpired);
    expect(aiFailureFromResponse(0, 'private network detail'), AiUnavailableReason.connection);
    expect(AiUnavailableReason.providerAuth.message, isNot(contains('private')));
  });

  test('AI diagnostics only include allowlisted fields and never raw messages', () {
    const id = '11111111-2222-4333-8444-555555555555';
    final diagnostic = aiDiagnosticFromResponse(503, {'code': 'provider_unavailable', 'requestId': id, 'attempts': 2, 'providerStatus': 503, 'elapsedMs': 1250, 'stage': 'provider', 'error': 'private API key and doctor', 'message': 'patient data'}, requestId: 'wrong');
    final text = formatAiDiagnostics(AiReviewResult(status: 'unavailable', reason: AiUnavailableReason.providerUnavailable, message: 'private doctor data', diagnostic: diagnostic, occurredAt: DateTime.utc(2026, 12, 14, 9, 30)));
    expect(text, contains('Status: unavailable'));
    expect(text, contains('Reason: providerUnavailable'));
    expect(text, contains('Code: provider_unavailable'));
    expect(text, contains('HTTP status: 503'));
    expect(text, contains('Request ID: $id'));
    expect(text, contains('Attempts: 2'));
    expect(text, contains('Provider HTTP status: 503'));
    expect(text, contains('Elapsed: 1250 ms'));
    expect(text, contains('Stage: provider'));
    expect(text, contains('Time (UTC): 2026-12-14T09:30:00.000Z'));
    expect(text, isNot(contains('private')));
    expect(text, isNot(contains('patient')));
    expect(text, isNot(contains('doctor')));
    final unsafe = aiDiagnosticFromResponse(999, {'code': 'private-key', 'requestId': 'private doctor', 'attempts': 99, 'providerStatus': 999, 'elapsedMs': -1, 'stage': 'private'}, requestId: id);
    expect(unsafe.code, isNull);
    expect(unsafe.httpStatus, isNull);
    expect(unsafe.requestId, id);
    expect(unsafe.attempts, isNull);
    expect(unsafe.providerStatus, isNull);
    expect(unsafe.elapsedMs, isNull);
    expect(unsafe.stage, isNull);
    expect(aiDiagnosticFromResponse(504, 'private upstream HTML').code, 'timeout');
    expect(aiDiagnosticFromResponse(503, 'private upstream HTML').code, 'service_unavailable');
    expect(aiDiagnosticFromResponse(0, 'private network detail').code, 'connection');
    expect(formatAiDiagnostics(const AiReviewResult(status: 'private', diagnostic: AiDiagnostic(code: 'private', requestId: 'private', stage: 'private'))), isNot(contains('private')));
  });

  test('AI review keeps safe failure diagnostics and generates unique correlation IDs', () async {
    const id = '11111111-2222-4333-8444-555555555555';
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    final failure = FakeAi(reviewError: const TravelAiException(AiUnavailableReason.timeout, diagnostic: AiDiagnostic(code: 'timeout', requestId: id, attempts: 1, providerStatus: 504, stage: 'provider')));
    final result = await AiReviewService(client: failure, cache: MemoryReviewCache()).review(plan, validation);
    expect(result.reason, AiUnavailableReason.timeout);
    expect(result.diagnostic?.requestId, id);
    expect(result.diagnostic?.attempts, 1);
    expect(result.diagnostic?.providerStatus, 504);
    expect(result.diagnostic?.elapsedMs, isNotNull);
    expect(result.occurredAt, isNotNull);
    expect(formatAiDiagnostics(result), contains('Request ID: $id'));
    final signedOut = await AiReviewService(client: FakeAi(available: false), cache: MemoryReviewCache()).review(plan, validation);
    expect(signedOut.diagnostic?.code, 'sign_in');
    expect(signedOut.diagnostic?.requestId, isNull);
    final first = newAiRequestId();
    final second = newAiRequestId();
    expect(safeAiRequestId(first), first);
    expect(safeAiRequestId(second), second);
    expect(first, isNot(second));
    expect(first[14], '4');
    expect('89ab'.contains(first[19]), isTrue);
  });

  test('incorrect AI correction suggestions never modify the deterministic plan', () async {
    final ai = FakeAi(reviewResponse: {'status': 'warning', 'issues': [{'type': 'routing_rule', 'doctorId': 'D001', 'description': 'Move doctor to Dubai', 'suggestedAction': 'Delete campaign', 'severity': 'high'}]});
    final plan = const TravelEngine().generate([CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur)]);
    final validation = const TravelValidator().validate(plan);
    final before = jsonEncode(plan.journeys.map((j) => j.toJson()).toList());
    final result = await AiReviewService(client: ai, cache: MemoryReviewCache()).review(plan, validation);
    expect(result.completed, isTrue);
    expect(jsonEncode(plan.journeys.map((j) => j.toJson()).toList()), before);
  });

  test('schedule sanitizer removes patient and contact lines', () {
    final sanitized = sanitizeScheduleText('December 10 2026 Thrisur - Dr. Tahsin\nPatient: Jane Doe\nPhone: 9876543210');
    expect(sanitized, contains('Thrisur'));
    expect(sanitized, isNot(contains('Jane')));
    expect(sanitized, isNot(contains('9876543210')));
  });
}
