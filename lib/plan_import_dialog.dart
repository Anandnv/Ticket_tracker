import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'plan_parser.dart';

/// Owns its text controller for the entire lifetime of the dialog route,
/// including the closing animation.
class PlanImportDialog extends StatefulWidget {
  const PlanImportDialog({super.key});

  @override
  State<PlanImportDialog> createState() => _PlanImportDialogState();
}

class _PlanImportDialogState extends State<PlanImportDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _review() {
    try {
      final result = parseTourPlanDetailed(_controller.text);
      Navigator.of(context).pop(result);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import monthly tour plan'),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Paste the monthly visit text. You will review parsed visits before applying.',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              maxLines: 12,
              autofocus: true,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'Paste the tour plan here…',
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _review,
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Review import'),
        ),
      ],
    );
  }
}
