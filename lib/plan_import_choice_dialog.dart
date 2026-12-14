import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import 'models.dart';
import 'plan_import_policy.dart';
import 'storage.dart';

class PlanImportDecision {
  const PlanImportDecision.apply(PlanImportMode choice) : mode = choice, goBack = false;
  const PlanImportDecision.goBack() : mode = null, goBack = true;

  final PlanImportMode? mode;
  final bool goBack;
}

class PlanImportChoiceDialog extends StatelessWidget {
  const PlanImportChoiceDialog({
    super.key,
    required this.existingCount,
    required this.importedCount,
    required this.keepPreview,
    required this.replacePreview,
  });

  final int existingCount;
  final int importedCount;
  final PlanImportPreview keepPreview;
  final PlanImportPreview replacePreview;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keepTicketWarning = _ticketWarning(keepPreview.reconciliation);
    final replaceTicketWarning = _ticketWarning(replacePreview.reconciliation);
    return AlertDialog(
      key: const ValueKey('plan-import-choice'),
      title: const Text('What should happen to your old plan?'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You have ${_visits(existingCount)}. This import contains ${_visits(importedCount)}.',
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('plan-import-keep'),
                onPressed: () => Navigator.pop(context, const PlanImportDecision.apply(PlanImportMode.keepExisting)),
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Keep old plans + add new'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              keepPreview.addedCount == 0
                  ? 'All existing visits stay across all months. No new visits will be added.'
                  : 'All existing visits stay across all months, including the imported month. Adds ${_visits(keepPreview.addedCount)}.',
              style: const TextStyle(fontSize: 12),
            ),
            if (keepPreview.duplicateCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                '${keepPreview.duplicateCount} duplicate ${keepPreview.duplicateCount == 1 ? 'visit already exists' : 'visits already exist'}; the existing ${keepPreview.duplicateCount == 1 ? 'copy stays' : 'copies stay'}.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (keepPreview.conflicts.isNotEmpty) ...[
              const SizedBox(height: 10),
              _warningBox(
                title: 'Different places on the same day',
                messages: [
                  for (final conflict in keepPreview.conflicts.take(3))
                    '${doctorDisplay(conflict.doctor)} · ${DateFormat('d MMM yyyy').format(conflict.date)}: ${conflict.locations.join(' and ')}. ${conflict.locations.length == 2 ? 'Both' : 'All'} will be kept.',
                  if (keepPreview.conflicts.length > 3)
                    'And ${keepPreview.conflicts.length - 3} more. Please review the visits.',
                ],
              ),
            ],
            if (keepTicketWarning != null) ...[
              const SizedBox(height: 10),
              _warningBox(
                title: 'Keep: ticket changes',
                messages: [keepTicketWarning, 'New visits can recalculate routes and remove tickets that no longer match.'],
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('plan-import-replace'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(color: colors.error),
                ),
                onPressed: () => Navigator.pop(context, const PlanImportDecision.apply(PlanImportMode.replaceAll)),
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Replace old plans with new'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$existingCount existing ${existingCount == 1 ? 'visit will' : 'visits will'} be removed across all months; only ${_visits(replacePreview.visits.length)} from this import will remain.',
              style: const TextStyle(fontSize: 12),
            ),
            if (replaceTicketWarning != null) ...[
              const SizedBox(height: 10),
              _warningBox(title: 'Replace: ticket changes', messages: [replaceTicketWarning]),
            ],
            const SizedBox(height: 12),
            Text(
              'Booking marks and edited ticket dates stay only for tickets that still exist.',
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('plan-import-back'),
          onPressed: () => Navigator.pop(context, const PlanImportDecision.goBack()),
          child: const Text('Go back'),
        ),
      ],
    );
  }

  static String _visits(int count) => '$count ${count == 1 ? 'visit' : 'visits'}';

  static String? _ticketWarning(ReconcileResult reconciliation) {
    final parts = <String>[];
    final booked = reconciliation.droppedBooked;
    final dates = reconciliation.droppedOverrides;
    if (booked > 0) {
      parts.add('$booked booked ticket ${booked == 1 ? 'mark' : 'marks'}');
    }
    if (dates > 0) {
      parts.add('$dates edited ticket ${dates == 1 ? 'date' : 'dates'}');
    }
    if (parts.isEmpty) return null;
    return 'Warning: ${parts.join(' and ')} would no longer match and would be removed.';
  }

  static Widget _warningBox({String? title, required List<String> messages}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xfffff5e5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xfff2d8a7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xff8a4b00)),
            ),
            const SizedBox(height: 4),
          ],
          for (final message in messages)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                message,
                style: const TextStyle(fontSize: 12, color: Color(0xff7a4a12)),
              ),
            ),
        ],
      ),
    );
  }
}
