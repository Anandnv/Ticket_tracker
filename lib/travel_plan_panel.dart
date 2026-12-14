import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import 'models.dart';
import 'travel_ai.dart';
import 'travel_engine.dart';
import 'travel_resolution.dart';
import 'travel_validation.dart';

String travelMonthLabel(TravelPlan plan) {
  final months = [...plan.campaigns, ...plan.excluded].map((c) => DateTime(c.date.year, c.date.month)).toSet().toList()..sort();
  if (months.isEmpty) return 'No plan loaded';
  if (months.length == 1) return DateFormat('MMMM yyyy').format(months.single);
  return '${DateFormat('MMMM yyyy').format(months.first)} – ${DateFormat('MMMM yyyy').format(months.last)}';
}

String aiReviewEmptyMessage({required bool busy, required AiReviewResult? result, required int automaticIssueCount}) {
  if (busy) return 'AI review is running. Wait for it to finish.';
  if (result == null) return 'AI review has not run. Tap Verify with AI on the Travel plan screen.';
  if (result.status == 'unavailable') {
    if (result.reason != null && result.reason != AiUnavailableReason.unknown) return result.reason!.message;
    final message = result.message;
    return message == null || message == AiUnavailableReason.unknown.message
        ? 'AI review is unavailable. Tap Verify with AI to retry.' : message;
  }
  if (result.completed && (result.review?.issues.isEmpty ?? true)) {
    if (automaticIssueCount > 0) {
      final issueLabel = '$automaticIssueCount ${automaticIssueCount == 1 ? 'issue' : 'issues'}';
      final cached = result.cached ? ' This result was cached.' : '';
      return 'AI returned no additional suggestions. Automatic validation found $issueLabel.$cached Tap Verify with AI for a fresh check.';
    }
    return result.cached
        ? 'AI completed and found no issues. This result was cached; tap Verify with AI for a fresh check.'
        : 'AI completed and found no issues.';
  }
  return 'No AI suggestions.';
}

String _doctorName(String id, TravelPlan plan, List<DoctorRecord> doctors) {
  for (final doctor in doctors) { if (doctor.id == id) return doctorDisplay(doctor.name); }
  for (final campaign in plan.campaigns) { if (campaign.doctorId == id) return doctorDisplay(campaign.doctorName); }
  return id;
}

String formatTravelRoutes(TravelPlan plan, List<DoctorRecord> doctors) {
  final buffer = StringBuffer('Karunya Camp Travel — Travel plan\n${travelMonthLabel(plan)}\n');
  if (plan.groups.isEmpty) { buffer.writeln('No travel routes.'); return buffer.toString().trimRight(); }
  for (final group in plan.groups) {
    final date = DateFormat('EEE, d MMM yyyy').format(group.date);
    final route = group.roundTrip ? '${group.from} <-> ${group.to} (round trip)' : '${group.from} -> ${group.to}';
    buffer.writeln('\n$date | $route');
    if (group.returnDate != null && dateKey(group.returnDate!) != dateKey(group.date)) buffer.writeln('Return: ${DateFormat('EEE, d MMM yyyy').format(group.returnDate!)}');
    buffer.writeln(group.doctorIds.map((id) => _doctorName(id, plan, doctors)).join(', '));
  }
  return buffer.toString().trimRight();
}

class TravelPlanPanel extends StatelessWidget {
  const TravelPlanPanel({super.key, required this.plan, required this.validation, required this.doctors,
    required this.aiBusy, required this.autoReview, required this.onGenerate, required this.onVerify,
    required this.onIssues, required this.onCorrections, required this.onRegenerate, required this.onCopy,
    required this.onAutoReview, this.aiResult, this.onSignIn, this.onCopyDiagnostics});
  final TravelPlan plan;
  final TravelValidation validation;
  final List<DoctorRecord> doctors;
  final AiReviewResult? aiResult;
  final bool aiBusy;
  final bool autoReview;
  final VoidCallback onGenerate;
  final VoidCallback onVerify;
  final VoidCallback onIssues;
  final VoidCallback onCorrections;
  final VoidCallback onRegenerate;
  final VoidCallback onCopy;
  final ValueChanged<bool> onAutoReview;
  final VoidCallback? onSignIn;
  final VoidCallback? onCopyDiagnostics;

  @override
  Widget build(BuildContext context) {
    final aiStatus = aiBusy ? 'RUNNING' : (aiResult?.completed == true ? 'COMPLETED (${aiResult?.review?.status ?? 'completed'})${aiResult?.cached == true ? ' (cached)' : ''}' : (aiResult?.status == 'unavailable' ? 'UNAVAILABLE' : 'NOT REQUESTED'));
    final color = validation.status == ValidationStatus.red ? const Color(0xffb42318) : (validation.status == ValidationStatus.yellow ? const Color(0xffa3510b) : const Color(0xff16704e));
    final aiColor = aiResult?.review?.status == 'error' ? const Color(0xffb42318) : (aiResult?.status == 'unavailable' || aiResult?.review?.status == 'warning' ? const Color(0xffa3510b) : (aiResult?.completed == true ? const Color(0xff16704e) : const Color(0xff60717c)));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Travel Plan — ${travelMonthLabel(plan)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Wrap(spacing: 12, runSpacing: 8, children: [
          _metric('Campaigns Included', validation.campaignsIncluded), _metric('Doctors', validation.doctors), _metric('Travel Entries', validation.travelEntries),
          _metric('Missing Journeys', validation.missingJourneys), _metric('Duplicate Journeys', validation.duplicateJourneys),
          _metric('Scheduling Conflicts', validation.schedulingConflicts), _metric('Unresolved Locations', validation.unresolvedLocations),
        ]),
        const SizedBox(height: 12),
        Row(children: [Icon(validation.status == ValidationStatus.red ? Icons.error_outline : (validation.status == ValidationStatus.yellow ? Icons.warning_amber_rounded : Icons.check_circle_outline), color: color), const SizedBox(width: 8), Expanded(child: Text('Automatic Validation: ${validation.label}', style: TextStyle(color: color, fontWeight: FontWeight.w700)))]),
        const SizedBox(height: 4),
        Text('AI Review: $aiStatus', style: TextStyle(color: aiColor, fontWeight: FontWeight.w600)),
        if (validation.passed && aiResult?.status == 'unavailable') const Padding(padding: EdgeInsets.only(top: 8), child: Text('Travel plan generated successfully. Automatic validation completed. AI review currently unavailable.', style: TextStyle(fontSize: 12))),
        if (aiResult?.status == 'unavailable' && aiResult?.reason != null && aiResult!.reason != AiUnavailableReason.unknown)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(aiResult!.reason!.message, style: const TextStyle(fontSize: 12))),
        if (!validation.passed && aiResult?.status == 'unavailable' && (aiResult?.reason == null || aiResult?.reason == AiUnavailableReason.unknown))
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(aiReviewEmptyMessage(busy: aiBusy, result: aiResult, automaticIssueCount: validation.issues.length), style: const TextStyle(fontSize: 12))),
        if (!aiBusy && aiResult?.completed == true && (aiResult?.review?.issues.isNotEmpty ?? false)) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${aiResult!.review!.issues.length} AI suggestion(s) — review only; no campaign records were changed.', style: const TextStyle(fontSize: 12))),
        if (!aiBusy && aiResult?.completed == true && (aiResult?.review?.issues.isEmpty ?? true) && validation.issues.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(aiReviewEmptyMessage(busy: aiBusy, result: aiResult, automaticIssueCount: validation.issues.length), style: const TextStyle(fontSize: 12))),
        const SizedBox(height: 10),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Automatic AI review for new or changed plans'), value: autoReview, onChanged: onAutoReview),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (onSignIn != null && (aiResult?.reason == AiUnavailableReason.signIn || aiResult?.reason == AiUnavailableReason.sessionExpired))
            OutlinedButton.icon(onPressed: onSignIn, icon: const Icon(Icons.login), label: const Text('Sign in')),
          FilledButton.icon(onPressed: onGenerate, icon: const Icon(Icons.route_outlined), label: const Text('Generate Travel Plan')),
          OutlinedButton.icon(onPressed: aiBusy ? null : onVerify, icon: const Icon(Icons.auto_awesome), label: const Text('Verify with AI')),
          OutlinedButton.icon(onPressed: onIssues, icon: const Icon(Icons.rule_folder_outlined), label: const Text('Review Issues')),
          if (onCopyDiagnostics != null && aiResult != null && !aiBusy)
            OutlinedButton.icon(onPressed: onCopyDiagnostics, icon: const Icon(Icons.bug_report_outlined), label: const Text('Copy AI diagnostics')),
          OutlinedButton.icon(onPressed: onCorrections, icon: const Icon(Icons.build_circle_outlined), label: const Text('Apply Verified Corrections')),
          OutlinedButton.icon(onPressed: onRegenerate, icon: const Icon(Icons.refresh), label: const Text('Regenerate')),
          OutlinedButton.icon(onPressed: onCopy, icon: const Icon(Icons.copy_all_outlined), label: const Text('Copy All Routes')),
        ]),
      ]))),
      if (plan.groups.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('No travel routes yet. Import a tour plan or add visits, then generate the travel plan.'))),
      for (final group in plan.groups) Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
        leading: Icon(group.roundTrip ? Icons.sync_alt : Icons.train_outlined, color: const Color(0xff0d8178)),
        title: Text(group.roundTrip ? '${group.from} ↔ ${group.to}' : '${group.from} → ${group.to}', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('${DateFormat('EEE, d MMM yyyy').format(group.date)}${group.returnDate != null && dateKey(group.returnDate!) != dateKey(group.date) ? ' · Return ${DateFormat('EEE, d MMM yyyy').format(group.returnDate!)}' : ''}\n${group.doctorIds.map((id) => _doctorName(id, plan, doctors)).join(', ')}'),
        trailing: group.roundTrip ? const Text('Round trip', style: TextStyle(fontSize: 11)) : null,
      )),
    ]);
  }

  Widget _metric(String label, int value) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: const Color(0xffedf4f5), borderRadius: BorderRadius.circular(8)), child: Text('$label: $value', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)));
}
