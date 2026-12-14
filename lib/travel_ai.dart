import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'plan_parser.dart';
import 'travel_engine.dart';
import 'travel_resolution.dart';
import 'travel_validation.dart';

class AiDoctorMatch {
  const AiDoctorMatch({required this.name, required this.doctorId});
  final String name;
  final String doctorId;
}

class AiCampaign {
  const AiCampaign({required this.date, required this.originalLocation, required this.doctorNames,
    required this.requiresReview, this.suggestedLocation, this.suggestedStationCode,
    this.doctorMatches = const [], this.dateText});
  final String date;
  final String originalLocation;
  final List<String> doctorNames;
  final bool requiresReview;
  final String? suggestedLocation;
  final String? suggestedStationCode;
  final List<AiDoctorMatch> doctorMatches;
  final String? dateText;
}

class AiUnderstanding {
  const AiUnderstanding({required this.campaigns, required this.warnings});
  final List<AiCampaign> campaigns;
  final List<String> warnings;

  static AiUnderstanding parse(Object? raw) {
    final data = _object(raw);
    _keys(data, {'campaigns', 'warnings'}, {'campaigns', 'warnings'});
    final campaigns = _list(data['campaigns'], 'campaigns');
    final warnings = _strings(data['warnings'], 'warnings');
    if (warnings.length > 100) throw const FormatException('AI returned too many warnings.');
    if (campaigns.isEmpty || campaigns.length > 200) throw const FormatException('AI returned no campaigns or too many campaigns.');
    final parsed = <AiCampaign>[];
    for (final value in campaigns) {
      final item = _object(value);
      _keys(item, {'date', 'originalLocation', 'suggestedLocation', 'suggestedStationCode', 'doctorNames', 'requiresReview', 'doctorMatches', 'dateText'},
          {'date', 'originalLocation', 'doctorNames', 'requiresReview'});
      final date = _string(item['date'], 'date', max: 10);
      if (strictDate(date) == null) throw const FormatException('AI returned an invalid campaign date.');
      final original = _string(item['originalLocation'], 'originalLocation', max: 160);
      final names = _strings(item['doctorNames'], 'doctorNames');
      if (names.isEmpty || names.length > 30) throw const FormatException('AI returned invalid doctor names.');
      final review = item['requiresReview'];
      if (review is! bool) throw const FormatException('AI returned an invalid review flag.');
      final matches = <AiDoctorMatch>[];
      if (item['doctorMatches'] != null) {
        final matchesRaw = _list(item['doctorMatches'], 'doctorMatches');
        if (matchesRaw.length > 30) throw const FormatException('AI returned too many doctor matches.');
        for (final match in matchesRaw) {
          final m = _object(match);
          _keys(m, {'name', 'doctorId'}, {'name', 'doctorId'});
          matches.add(AiDoctorMatch(name: _string(m['name'], 'name', max: 100), doctorId: _string(m['doctorId'], 'doctorId', max: 100)));
        }
      }
      parsed.add(AiCampaign(date: date, originalLocation: original, doctorNames: names, requiresReview: review,
          suggestedLocation: _optionalString(item['suggestedLocation'], 'suggestedLocation', 160),
          suggestedStationCode: _optionalString(item['suggestedStationCode'], 'suggestedStationCode', 12),
          doctorMatches: matches, dateText: _optionalString(item['dateText'], 'dateText', 160)));
    }
    return AiUnderstanding(campaigns: parsed, warnings: warnings);
  }
}

class AiIssue {
  const AiIssue({required this.type, required this.description, required this.suggestedAction,
    required this.severity, this.doctorId, this.date});
  final String type;
  final String description;
  final String suggestedAction;
  final String severity;
  final String? doctorId;
  final String? date;
  Map<String, dynamic> toJson() => {'type': type, 'description': description, 'suggestedAction': suggestedAction,
    'severity': severity, if (doctorId != null) 'doctorId': doctorId, if (date != null) 'date': date};
}

class AiReview {
  const AiReview({required this.status, required this.issues});
  final String status;
  final List<AiIssue> issues;
  Map<String, dynamic> toJson() => {'status': status, 'issues': issues.map((i) => i.toJson()).toList()};

  static AiReview parse(Object? raw) {
    final data = _object(raw);
    _keys(data, {'status', 'issues'}, {'status', 'issues'});
    final status = _string(data['status'], 'status', max: 12);
    if (!const {'passed', 'warning', 'error'}.contains(status)) throw const FormatException('AI returned an unsupported review status.');
    final issues = <AiIssue>[];
    for (final value in _list(data['issues'], 'issues')) {
      final item = _object(value);
      _keys(item, {'type', 'doctorId', 'date', 'description', 'suggestedAction', 'severity'}, {'type', 'description', 'suggestedAction', 'severity'});
      final type = _string(item['type'], 'type', max: 50);
      if (!const {'missing_connection', 'missing_journey', 'duplicate_journey', 'doctor_mismatch', 'location_mapping', 'date_inconsistency', 'scheduling_conflict', 'routing_rule', 'interpretation', 'grouping', 'other', 'invalid_ai_reference'}.contains(type)) {
        throw const FormatException('AI returned an unsupported issue type.');
      }
      final severity = _string(item['severity'], 'severity', max: 10);
      if (!const {'low', 'medium', 'high'}.contains(severity)) throw const FormatException('AI returned an unsupported severity.');
      final date = _optionalString(item['date'], 'date', 10);
      if (date != null && strictDate(date) == null) throw const FormatException('AI returned an invalid issue date.');
      final doctor = _optionalString(item['doctorId'], 'doctorId', 30);
      if (doctor != null && !RegExp(r'^D\d{3,}$').hasMatch(doctor)) throw const FormatException('AI returned a non-anonymized doctor ID.');
      issues.add(AiIssue(type: type, description: _string(item['description'], 'description', max: 500),
          suggestedAction: _string(item['suggestedAction'], 'suggestedAction', max: 500), severity: severity, doctorId: doctor, date: date));
    }
    if (issues.length > 100) throw const FormatException('AI returned too many issues.');
    return AiReview(status: status, issues: issues);
  }
}

abstract class TravelAiClient {
  bool get isAvailable;
  Future<Object?> understand(Map<String, dynamic> payload);
  Future<Object?> review(Map<String, dynamic> payload);
}

class HybridImportService {
  const HybridImportService({required this.doctors, this.locationAliases = const [], this.doctorAliases = const []});
  final List<DoctorRecord> doctors;
  final List<LocationAlias> locationAliases;
  final List<DoctorAlias> doctorAliases;

  PlanImportDraft prepare(PlanImportDraft draft) {
    final locationResolver = LocationResolver(aliases: locationAliases);
    final doctorResolver = DoctorResolver(doctors: doctors, aliases: doctorAliases);
    final entries = <PlanImportEntry>[];
    for (final entry in draft.entries) {
      final doctor = doctors.isEmpty ? null : doctorResolver.resolve(entry.doctor);
      final location = entry.locationResolution ?? (entry.originalLocation == null ? null : locationResolver.resolve(entry.originalLocation!));
      final city = entry.city ?? (location?.stationCode == 'TCR' ? CampCity.thrissur : (location?.stationCode == 'TVC' ? CampCity.trivandrum : null));
      final explicit = entry.doctorId == null ? null : doctors.where((d) => d.id == entry.doctorId).firstOrNull;
      final chosen = explicit ?? doctor?.doctor;
      entries.add(PlanImportEntry(doctor: chosen?.name ?? entry.doctor, day: entry.day, month: entry.month, year: entry.year, city: city,
          doctorId: chosen?.id ?? entry.doctorId, doctorNeedsReview: entry.doctorId == null && (entry.doctorNeedsReview || (doctor != null && doctor.doctor == null)),
          originalLocation: entry.originalLocation, locationResolution: location, dateNeedsReview: entry.dateNeedsReview, sourceWeekday: entry.sourceWeekday));
    }
    return PlanImportDraft(entries: entries, warnings: draft.warnings);
  }

  Future<PlanImportDraft> understand(String text, TravelAiClient client) async {
    final sanitized = sanitizeScheduleText(text);
    if (sanitized.trim().isEmpty) throw const FormatException('No campaign schedule text was found.');
    final raw = await client.understand({'text': sanitized, 'doctors': doctors.map((d) => d.toJson()).toList()});
    final ai = AiUnderstanding.parse(raw);
    final evidence = datesInText(text);
    final locationResolver = LocationResolver(aliases: locationAliases);
    final doctorResolver = DoctorResolver(doctors: doctors, aliases: doctorAliases);
    final warnings = [...ai.warnings];
    final entries = <PlanImportEntry>[];
    for (final campaign in ai.campaigns) {
      final date = strictDate(campaign.date)!;
      final dateVerified = evidence.contains(campaign.date);
      if (!dateVerified) warnings.add('AI date ${campaign.date} could not be verified from the text; confirm it before applying.');
      if (campaign.suggestedStationCode != null && stationByCode(campaign.suggestedStationCode) == null) {
        warnings.add('AI suggested an unverified station code (${campaign.suggestedStationCode}); it was ignored.');
      }
      final location = locationResolver.resolve(campaign.originalLocation, suggestedLocation: campaign.suggestedLocation,
          suggestedStationCode: campaign.suggestedStationCode, aiRequiresReview: campaign.requiresReview);
      if (location.source == 'ai-suggestion' || location.source == 'ambiguous') warnings.add('Confirm the location for "${campaign.originalLocation}".');
      for (final name in campaign.doctorNames) {
        final match = campaign.doctorMatches.where((m) => doctorKey(m.name) == doctorKey(name)).firstOrNull;
        final doctor = doctorResolver.resolve(name, suggestedId: match?.doctorId);
        if (doctor.source == 'invalid-ai-doctor') warnings.add('AI suggested an unknown doctor ID for "$name"; it was ignored.');
        final city = location.stationCode == 'TCR' ? CampCity.thrissur : (location.stationCode == 'TVC' ? CampCity.trivandrum : null);
        entries.add(PlanImportEntry(doctor: doctor.doctor?.name ?? normalizeDoctorName(name), day: date.day, month: date.month, year: date.year,
            city: city, doctorId: doctor.doctor?.id, doctorNeedsReview: doctor.doctor == null,
            originalLocation: campaign.originalLocation, locationResolution: location, dateNeedsReview: !dateVerified, sourceWeekday: weekdayForDate(text, campaign.date, campaign.dateText)));
      }
    }
    return PlanImportDraft(entries: entries, warnings: warnings);
  }
}

abstract class AiReviewCache {
  Future<AiReview?> get(String key);
  Future<void> put(String key, AiReview review);
}

class MemoryReviewCache implements AiReviewCache {
  final Map<String, AiReview> _values = {};
  @override
  Future<AiReview?> get(String key) async => _values[key];
  @override
  Future<void> put(String key, AiReview review) async { _values[key] = review; }
}

class PreferencesReviewCache implements AiReviewCache {
  static const _prefix = 'travel.ai.review.v1.';
  @override
  Future<AiReview?> get(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$key');
    if (raw == null) return null;
    try { return AiReview.parse(jsonDecode(raw)); } catch (_) { return null; }
  }
  @override
  Future<void> put(String key, AiReview review) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefix$key', jsonEncode(review.toJson()));
  }
}

enum AiUnavailableReason {
  signIn, sessionExpired, connection, timeout, quota, notConfigured, serviceUnavailable,
  authUnavailable, providerAuth, providerModel, providerRequest, providerUnavailable, providerError,
  invalidRequest, invalidResponse, unknown;

  String get message => switch (this) {
    signIn => 'Sign in to enable AI review.',
    sessionExpired => 'Your session expired. Sign in again, then tap Verify with AI.',
    connection => 'Could not reach the AI service. Check your internet connection and tap Verify with AI to retry.',
    timeout => 'The AI service timed out. Wait a minute, then tap Verify with AI; automatic validation still works.',
    quota => 'The Gemini free quota was reached. Try again later; automatic validation still works.',
    notConfigured => 'AI is not configured in Supabase. Check the Gemini key in Edge Function secrets.',
    serviceUnavailable => 'The AI service is temporarily unavailable. Tap Verify with AI to retry.',
    authUnavailable => 'The AI service could not verify your session. Try again shortly.',
    providerAuth => 'Gemini rejected access. Check the Gemini API key and API access in Google AI Studio.',
    providerModel => 'The configured Gemini model is unavailable. Check the model setting in Supabase.',
    providerRequest => 'Gemini rejected this request. Check the model configuration or try again.',
    providerUnavailable => 'Gemini is temporarily unavailable. Wait a minute, then tap Verify with AI; automatic validation still works.',
    providerError => 'Gemini could not complete the review. Check the Gemini key, model and free quota, or tap Verify with AI to retry.',
    invalidRequest => 'The AI service could not read this plan. Automatic validation still works; try regenerating.',
    invalidResponse => 'Gemini returned an unreadable response. Tap Verify with AI to retry.',
    unknown => 'AI review currently unavailable.',
  };
}

class AiDiagnostic {
  const AiDiagnostic({this.code, this.httpStatus, this.requestId, this.attempts, this.providerStatus, this.elapsedMs, this.stage});
  final String? code;
  final int? httpStatus;
  final String? requestId;
  final int? attempts;
  final int? providerStatus;
  final int? elapsedMs;
  final String? stage;
}

const _aiDiagnosticCodes = {'auth', 'auth_unavailable', 'not_configured', 'quota', 'timeout', 'provider_auth', 'provider_model', 'provider_request', 'provider_unavailable', 'provider', 'invalid_request', 'invalid_json', 'action', 'method', 'too_large', 'invalid_ai_json', 'invalid_ai_response', 'sign_in', 'connection', 'invalid_response', 'service_unavailable', 'unknown'};
const _aiDiagnosticStages = {'client', 'auth', 'request', 'config', 'provider', 'response', 'review', 'cache'};

String? safeAiDiagnosticCode(Object? value) => value is String && _aiDiagnosticCodes.contains(value) ? value : null;
String? safeAiDiagnosticStage(Object? value) => value is String && _aiDiagnosticStages.contains(value) ? value : null;
String? safeAiRequestId(Object? value) => value is String && RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(value) ? value.toLowerCase() : null;
int? _aiDiagnosticInt(Object? value, int min, int max) => value is int && value >= min && value <= max ? value : null;

String? _aiHttpDiagnosticCode(int status) {
  if (status == 0) return 'connection';
  if (status == 401 || status == 403) return 'auth';
  if (status == 408 || status == 504) return 'timeout';
  if (status == 404 || status >= 500 && status <= 599) return 'service_unavailable';
  if (status == 429) return 'quota';
  return null;
}

String _aiReasonCode(AiUnavailableReason reason) => switch (reason) {
  AiUnavailableReason.signIn => 'sign_in', AiUnavailableReason.sessionExpired => 'auth', AiUnavailableReason.connection => 'connection',
  AiUnavailableReason.timeout => 'timeout', AiUnavailableReason.quota => 'quota', AiUnavailableReason.notConfigured => 'not_configured',
  AiUnavailableReason.serviceUnavailable => 'service_unavailable', AiUnavailableReason.authUnavailable => 'auth_unavailable',
  AiUnavailableReason.providerAuth => 'provider_auth', AiUnavailableReason.providerModel => 'provider_model', AiUnavailableReason.providerRequest => 'provider_request',
  AiUnavailableReason.providerUnavailable => 'provider_unavailable', AiUnavailableReason.providerError => 'provider', AiUnavailableReason.invalidRequest => 'invalid_request',
  AiUnavailableReason.invalidResponse => 'invalid_response', AiUnavailableReason.unknown => 'unknown',
};

AiDiagnostic aiDiagnosticFromResponse(int status, Object? details, {String? requestId, int? elapsedMs}) {
  final data = details is Map ? details : const {};
  final code = safeAiDiagnosticCode(data['code']) ?? _aiHttpDiagnosticCode(status);
  return AiDiagnostic(code: code, httpStatus: _aiDiagnosticInt(status, 0, 599),
      requestId: safeAiRequestId(data['requestId']) ?? safeAiRequestId(requestId), attempts: _aiDiagnosticInt(data['attempts'], 0, 2),
      providerStatus: _aiDiagnosticInt(data['providerStatus'], 100, 599), elapsedMs: _aiDiagnosticInt(data['elapsedMs'], 0, 600000) ?? _aiDiagnosticInt(elapsedMs, 0, 600000),
      stage: safeAiDiagnosticStage(data['stage']));
}

AiDiagnostic aiLocalDiagnostic(String code, {String? requestId, int? elapsedMs, String stage = 'client'}) => AiDiagnostic(
    code: safeAiDiagnosticCode(code), requestId: safeAiRequestId(requestId), elapsedMs: _aiDiagnosticInt(elapsedMs, 0, 600000), stage: safeAiDiagnosticStage(stage));

class TravelAiException implements Exception {
  const TravelAiException(this.reason, {this.diagnostic});
  final AiUnavailableReason reason;
  final AiDiagnostic? diagnostic;
}

class AiReviewResult {
  const AiReviewResult({required this.status, this.review, this.cached = false, this.message, this.reason, this.diagnostic, this.occurredAt});
  final String status; // completed, unavailable
  final AiReview? review;
  final bool cached;
  final String? message;
  final AiUnavailableReason? reason;
  final AiDiagnostic? diagnostic;
  final DateTime? occurredAt;
  bool get completed => status == 'completed';
}

String formatAiDiagnostics(AiReviewResult? result) {
  final diagnostic = result?.diagnostic;
  final status = result?.status;
  final safeStatus = status == 'completed' ? 'completed' : (status == 'unavailable' ? 'unavailable' : 'not requested');
  final reason = result?.reason?.name;
  final code = safeAiDiagnosticCode(diagnostic?.code);
  final httpStatus = _aiDiagnosticInt(diagnostic?.httpStatus, 0, 599);
  final requestId = safeAiRequestId(diagnostic?.requestId);
  final attempts = _aiDiagnosticInt(diagnostic?.attempts, 0, 2);
  final providerStatus = _aiDiagnosticInt(diagnostic?.providerStatus, 100, 599);
  final elapsedMs = _aiDiagnosticInt(diagnostic?.elapsedMs, 0, 600000);
  final stage = safeAiDiagnosticStage(diagnostic?.stage);
  final occurredAt = result?.occurredAt?.toUtc().toIso8601String();
  return [
    'AI diagnostics',
    'Status: $safeStatus',
    if (reason != null) 'Reason: $reason',
    if (code != null) 'Code: $code',
    if (httpStatus != null) 'HTTP status: $httpStatus',
    if (requestId != null) 'Request ID: $requestId',
    if (attempts != null) 'Attempts: $attempts',
    if (providerStatus != null) 'Provider HTTP status: $providerStatus',
    if (elapsedMs != null) 'Elapsed: $elapsedMs ms',
    if (stage != null) 'Stage: $stage',
    if (occurredAt != null) 'Time (UTC): $occurredAt',
  ].join('\n');
}

class AiReviewService {
  AiReviewService({required this.client, required this.cache});
  final TravelAiClient? client;
  final AiReviewCache cache;
  final Map<String, Future<AiReviewResult>> _inFlight = {};

  Future<AiReviewResult> review(TravelPlan plan, TravelValidation validation, {bool forceRefresh = false}) {
    final key = reviewFingerprint(plan, validation);
    final running = _inFlight[key];
    if (running != null) return running;
    final future = _review(key, plan, validation, forceRefresh: forceRefresh);
    _inFlight[key] = future;
    return future.whenComplete(() { _inFlight.remove(key); });
  }

  Future<AiReviewResult> _review(String key, TravelPlan plan, TravelValidation validation, {required bool forceRefresh}) async {
    final stopwatch = Stopwatch()..start();
    if (!forceRefresh) {
      try {
        final cached = await cache.get(key);
        if (cached != null && (!validation.hasErrors || cached.issues.isNotEmpty)) {
          return AiReviewResult(status: 'completed', review: cached, cached: true, occurredAt: DateTime.now(), diagnostic: AiDiagnostic(stage: 'cache', elapsedMs: stopwatch.elapsedMilliseconds));
        }
      } catch (_) { /* Cache failure must not block AI or deterministic routing. */ }
    }
    if (client == null || !client!.isAvailable) return AiReviewResult(status: 'unavailable', reason: AiUnavailableReason.signIn, message: 'Sign in to enable AI review.', occurredAt: DateTime.now(), diagnostic: aiLocalDiagnostic('sign_in', elapsedMs: stopwatch.elapsedMilliseconds));
    try {
      final payload = anonymizedReviewPayload(plan, validation);
      final result = AiReview.parse(await client!.review(payload));
      final allowed = (payload['doctorIds'] as List).cast<String>().toSet();
      final issues = <AiIssue>[];
      for (final issue in result.issues) {
        if (issue.doctorId != null && !allowed.contains(issue.doctorId)) {
          issues.add(const AiIssue(type: 'invalid_ai_reference', description: 'AI referenced an unknown doctor ID; the suggestion was ignored.', suggestedAction: 'Review the confirmed doctor assignments.', severity: 'medium'));
        } else { issues.add(issue); }
      }
      final safeStatus = (issues.isNotEmpty && result.status == 'passed') ||
          (issues.isEmpty && (result.status == 'error' || (result.status == 'passed' && validation.hasErrors)))
          ? 'warning' : result.status;
      final safe = AiReview(status: safeStatus, issues: issues);
      // Do not cache an empty response that ignored a known automatic error.
      if (!validation.hasErrors || safe.issues.isNotEmpty) {
        try { await cache.put(key, safe); } catch (_) { /* The successful response is still valid without cache. */ }
      }
      return AiReviewResult(status: 'completed', review: safe, occurredAt: DateTime.now(), diagnostic: AiDiagnostic(stage: 'review', elapsedMs: stopwatch.elapsedMilliseconds));
    } on TravelAiException catch (error) {
      final diagnostic = error.diagnostic;
      return AiReviewResult(status: 'unavailable', reason: error.reason, message: error.reason.message, occurredAt: DateTime.now(), diagnostic: AiDiagnostic(code: diagnostic?.code ?? _aiReasonCode(error.reason), httpStatus: diagnostic?.httpStatus, requestId: diagnostic?.requestId, attempts: diagnostic?.attempts, providerStatus: diagnostic?.providerStatus, elapsedMs: diagnostic?.elapsedMs ?? stopwatch.elapsedMilliseconds, stage: diagnostic?.stage ?? 'review'));
    } on FormatException {
      return AiReviewResult(status: 'unavailable', reason: AiUnavailableReason.invalidResponse, message: AiUnavailableReason.invalidResponse.message, occurredAt: DateTime.now(), diagnostic: aiLocalDiagnostic('invalid_response', elapsedMs: stopwatch.elapsedMilliseconds, stage: 'response'));
    } catch (_) {
      return AiReviewResult(status: 'unavailable', reason: AiUnavailableReason.unknown, message: 'AI review currently unavailable.', occurredAt: DateTime.now(), diagnostic: aiLocalDiagnostic('unknown', elapsedMs: stopwatch.elapsedMilliseconds, stage: 'review'));
    }
  }
}

// Bump when review instructions change so old empty responses are not reused.
const _aiReviewCacheVersion = 'ai-review-v2';

String reviewFingerprint(TravelPlan plan, TravelValidation validation) {
  final campaigns = [...plan.campaigns]..sort((a, b) => a.id.compareTo(b.id));
  final journeys = [...plan.journeys]..sort((a, b) => a.id.compareTo(b.id));
  final groups = [...plan.groups]..sort((a, b) => a.id.compareTo(b.id));
  final excluded = [...plan.excluded]..sort((a, b) => a.id.compareTo(b.id));
  final data = {'version': routingVersion, 'aiReviewVersion': _aiReviewCacheVersion, 'campaigns': campaigns.map((c) => c.toJson()).toList(), 'excluded': excluded.map((c) => c.toJson()).toList(),
    'journeys': journeys.map((j) => j.toJson()).toList(), 'groups': groups.map((g) => g.toJson()).toList(),
    'validation': {'status': validation.label, 'missing': validation.missingJourneys, 'duplicates': validation.duplicateJourneys,
      'conflicts': validation.schedulingConflicts, 'unresolved': validation.unresolvedLocations,
      'issues': validation.issues.map((i) => [i.type, i.doctorId, i.date]).toList()}};
  return sha256.convert(utf8.encode(jsonEncode(_canonical(data)))).toString();
}

Map<String, dynamic> anonymizedReviewPayload(TravelPlan plan, TravelValidation validation) {
  final ids = plan.doctorIds;
  final mapping = <String, String>{for (var i = 0; i < ids.length; i++) ids[i]: 'D${(i + 1).toString().padLeft(3, '0')}'};
  final campaignIds = plan.campaigns.map((c) => c.id).toSet().toList()..sort();
  final journeyIds = plan.journeys.map((j) => j.id).toSet().toList()..sort();
  final groupIds = plan.groups.map((g) => g.id).toSet().toList()..sort();
  final campaignMap = {for (var i = 0; i < campaignIds.length; i++) campaignIds[i]: 'C${(i + 1).toString().padLeft(3, '0')}'};
  final journeyMap = {for (var i = 0; i < journeyIds.length; i++) journeyIds[i]: 'J${(i + 1).toString().padLeft(3, '0')}'};
  final groupMap = {for (var i = 0; i < groupIds.length; i++) groupIds[i]: 'G${(i + 1).toString().padLeft(3, '0')}'};
  return {
    'version': routingVersion,
    'doctorIds': mapping.values.toList(),
    'campaigns': plan.campaigns.map((c) => {'id': campaignMap[c.id], 'doctorId': mapping[c.doctorId], 'date': dateKey(c.date),
      'location': safeLocationForAi(c.location), 'originalLocation': safeLocationForAi(c.originalLocation), 'stationCode': c.stationCode,
      'status': c.status.name, 'manual': c.manual, if (c.manual && c.from != null) 'from': safeLocationForAi(c.from!), if (c.manual) 'includeReturn': c.includeReturn}).toList(),
    'journeys': plan.journeys.map((j) => {'id': journeyMap[j.id], 'doctorId': mapping[j.doctorId], 'from': safeLocationForAi(j.from), 'to': safeLocationForAi(j.to),
      'date': dateKey(j.date), 'weekday': j.computedWeekday, 'kind': j.kind, 'campaignIds': j.campaignIds.map((id) => campaignMap[id]).toList()}).toList(),
    'groups': plan.groups.map((g) => {'id': groupMap[g.id], 'from': safeLocationForAi(g.from), 'to': safeLocationForAi(g.to), 'date': dateKey(g.date),
      'doctorIds': g.doctorIds.map((id) => mapping[id]).toList(), 'journeyIds': g.journeyIds.map((id) => journeyMap[id]).toList(), 'roundTrip': g.roundTrip,
      if (g.returnDate != null) 'returnDate': dateKey(g.returnDate!)}).toList(),
    'validation': {'status': validation.label, 'missingJourneys': validation.missingJourneys, 'duplicateJourneys': validation.duplicateJourneys,
      'schedulingConflicts': validation.schedulingConflicts, 'unresolvedLocations': validation.unresolvedLocations,
      'issues': validation.issues.map((i) => {'type': i.type, if (i.doctorId != null) 'doctorId': mapping[i.doctorId], if (i.date != null) 'date': i.date}).toList()},
    'rules': ['Home station TIR', 'Standalone TCR: separate outbound and return', 'Standalone TVC: combined round trip',
      'Consecutive verified Kerala campaigns connect directly; no unnecessary return', 'Consecutive TCR to TVC or TVC to TCR is direct', 'Outside and unknown names are preserved', 'Only Dubai is excluded', 'A doctor in different campaign locations on the same date is a scheduling conflict', 'Group identical shared journeys without changing individual requirements'],
  };
}

DateTime? strictDate(String value) {
  if (!RegExp(r'^20\d{2}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final parts = value.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]);
  return date.year == parts[0] && date.month == parts[1] && date.day == parts[2] ? date : null;
}

Set<String> datesInText(String text) {
  const months = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december'];
  final years = RegExp(r'\b20\d{2}\b').allMatches(text).map((m) => int.parse(m.group(0)!)).toSet();
  for (final m in RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2})\b').allMatches(text)) { years.add(2000 + int.parse(m.group(3)!)); }
  final globalYear = years.length == 1 ? years.single : null;
  final monthWords = RegExp(r'\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b', caseSensitive: false).allMatches(text).map((m) => m.group(1)!.toLowerCase().substring(0, 3)).toSet();
  final globalMonth = monthWords.length == 1 ? months.indexWhere((m) => m.startsWith(monthWords.single)) + 1 : null;
  final found = <String>{};
  void add(int? year, int month, int day) {
    if (year == null || month < 1 || month > 12 || day < 1 || day > 31) return;
    final date = DateTime(year, month, day);
    if (date.year == year && date.month == month && date.day == day) found.add(dateKey(date));
  }
  final isoDates = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b').allMatches(text).toList();
  for (final m in isoDates) { add(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!)); }
  for (final m in RegExp(r'\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}|\d{2}))?\b').allMatches(text)) {
    // The tail of an ISO date is not a separate day/month date.
    if (isoDates.any((iso) => m.start >= iso.start && m.start < iso.end)) continue;
    final raw = m.group(3);
    final year = raw == null ? globalYear : (raw.length == 2 ? 2000 + int.parse(raw) : int.parse(raw));
    add(year, int.parse(m.group(2)!), int.parse(m.group(1)!));
  }
  final names = r'\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b';
  int month(String raw) { final key = raw.toLowerCase().substring(0, 3); return months.indexWhere((m) => m.startsWith(key)) + 1; }
  // The day must end at a word boundary so "December 2026" is not day 20.
  for (final m in RegExp('$names\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:\\s*[,.-]?\\s*(20\\d{2})\\b)?', caseSensitive: false).allMatches(text)) {
    add(m.group(3) == null ? globalYear : int.parse(m.group(3)!), month(m.group(1)!), int.parse(m.group(2)!));
  }
  for (final m in RegExp('\\b(\\d{1,2})(?:st|nd|rd|th)?\\s+$names(?:\\s*[,.-]?\\s*(20\\d{2})\\b)?', caseSensitive: false).allMatches(text)) {
    add(m.group(3) == null ? globalYear : int.parse(m.group(3)!), month(m.group(2)!), int.parse(m.group(1)!));
  }
  if (globalMonth != null && globalYear != null) {
    for (final line in text.split(RegExp(r'\r?\n'))) {
      final day = dayOnlyFromPlanRow(line);
      if (day != null) add(globalYear, globalMonth, day);
    }
  }
  return found;
}

String? weekdayForDate(String text, String date, [String? dateText]) {
  final weekday = RegExp(r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b', caseSensitive: false);
  final supplied = weekday.firstMatch(dateText ?? '');
  if (supplied != null) return supplied.group(1);
  final lines = text.split(RegExp(r'\r?\n'));
  final headings = lines.where((line) => !weekday.hasMatch(line) && dayOnlyFromPlanRow(line) == null && !RegExp(r'\b\d{1,2}\s*[-/]|\b\d{1,2}\s+(?:january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b|\b(?:january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\s+\d{1,2}\b', caseSensitive: false).hasMatch(line) && RegExp(r'\b(?:20\d{2}|january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b', caseSensitive: false).hasMatch(line)).join('\n');
  for (final line in lines) {
    final match = weekday.firstMatch(line);
    if (match == null || !RegExp(r'\d').hasMatch(line)) continue;
    if (datesInText(line).contains(date) || (headings.isNotEmpty && datesInText('$headings\n$line').contains(date))) return match.group(1);
  }
  return null;
}

String safeLocationForAi(String value) {
  final safe = sanitizeScheduleText(value);
  return safe.isEmpty ? '[redacted]' : safe;
}

String sanitizeScheduleText(String text) {
  final sensitive = RegExp(r'\b(patient|patients|diagnosis|prescription|blood|aadhaar|aadhar|passport|mrn|phone|mobile|email|dob)\b|\bmedical\s+(?:record|history)\b|\btreatment\s+plan\b|\baddress\s*:', caseSensitive: false);
  final lines = text.split(RegExp(r'\r?\n')).where((line) => !sensitive.hasMatch(line)).map((line) => line
      .replaceAll(RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false), '[redacted]')
      .replaceAll(RegExp(r'\b\d{10,}\b'), '[redacted]')
      .replaceAll(RegExp(r'\b\d{5}[ -]\d{5}\b'), '[redacted]')).where((line) => line.trim().isNotEmpty);
  return lines.join('\n').trim();
}

Map<String, dynamic> _object(Object? raw) {
  if (raw is String) { try { raw = jsonDecode(raw); } catch (_) { throw const FormatException('AI returned invalid JSON.'); } }
  if (raw is! Map) throw const FormatException('AI returned a non-object response.');
  return Map<String, dynamic>.from(raw);
}
void _keys(Map<String, dynamic> value, Set<String> allowed, Set<String> required) {
  if (value.keys.any((k) => !allowed.contains(k)) || required.any((k) => !value.containsKey(k))) throw const FormatException('AI response schema mismatch.');
}
List<dynamic> _list(Object? value, String field) { if (value is! List) throw FormatException('Invalid AI $field.'); return value; }
List<String> _strings(Object? value, String field) {
  final list = _list(value, field);
  if (list.any((v) => v is! String || v.trim().isEmpty || v.length > 500)) throw FormatException('Invalid AI $field.');
  return list.cast<String>();
}
String _string(Object? value, String field, {int max = 500}) {
  if (value is! String || value.trim().isEmpty || value.length > max) throw FormatException('Invalid AI $field.');
  return value.trim();
}
String? _optionalString(Object? value, String field, int max) {
  if (value == null) return null;
  return _string(value, field, max: max);
}
Object? _canonical(Object? value) {
  if (value is Map) { final keys = value.keys.map((k) => k.toString()).toList()..sort(); return {for (final k in keys) k: _canonical(value[k])}; }
  if (value is List) return value.map(_canonical).toList();
  return value;
}
