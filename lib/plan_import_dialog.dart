import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'models.dart';
import 'plan_parser.dart';

const _monthLabels = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

enum _LocationChoice { thrissur, trivandrum, other }

class _CustomRouteFields {
  final from = TextEditingController();
  final to = TextEditingController();
  bool includeReturn = false;

  void clear() {
    from.clear();
    to.clear();
    includeReturn = false;
  }

  void dispose() {
    from.dispose();
    to.dispose();
  }
}

/// Owns its controllers for the entire lifetime of the dialog route,
/// including the closing animation.
class PlanImportDialog extends StatefulWidget {
  const PlanImportDialog({super.key});

  @override
  State<PlanImportDialog> createState() => _PlanImportDialogState();
}

class _PlanImportDialogState extends State<PlanImportDialog> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _yearController = TextEditingController();
  final Map<int, _LocationChoice> _locations = {};
  final Map<int, _CustomRouteFields> _customFields = {};
  PlanImportDraft? _draft;
  int? _month;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _yearController.dispose();
    for (final fields in _customFields.values) {
      fields.dispose();
    }
    super.dispose();
  }

  void _review() {
    try {
      final draft = analyzeTourPlan(_controller.text);
      if (draft.needsDetails) {
        FocusScope.of(context).unfocus();
        setState(() {
          _draft = draft;
          _locations.clear();
          for (final fields in _customFields.values) {
            fields.clear();
          }
          _yearController.clear();
          _month = null;
          _error = null;
        });
      } else {
        Navigator.of(context).pop(draft.resolve());
      }
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _completeDetails() {
    try {
      final result = _draft!.resolve(
        defaultYear: int.tryParse(_yearController.text.trim()),
        defaultMonth: _month,
        locations: {
          for (final entry in _locations.entries)
            if (entry.value == _LocationChoice.thrissur)
              entry.key: CampCity.thrissur
            else if (entry.value == _LocationChoice.trivandrum)
              entry.key: CampCity.trivandrum,
        },
        customRoutes: {
          for (final entry in _locations.entries)
            if (entry.value == _LocationChoice.other)
              entry.key: ManualImportRoute(
                from: _customFields[entry.key]!.from.text,
                to: _customFields[entry.key]!.to.text,
                includeReturn: _customFields[entry.key]!.includeReturn,
              ),
        },
      );
      Navigator.of(context).pop(result);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _locationPicker(int index, PlanImportEntry entry) {
    final month = entry.month;
    final day = month == null || month < 1 || month > 12
        ? 'day ${entry.day}'
        : '${entry.day} ${_monthLabels[month - 1]}';
    final fields = _customFields[index];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InputDecorator(
            decoration: InputDecoration(labelText: '${doctorDisplay(entry.doctor)} · $day'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<_LocationChoice>(
                key: ValueKey('import-location-$index'),
                value: _locations[index],
                hint: const Text('Choose location'),
                isDense: true,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: _LocationChoice.thrissur, child: Text('Thrissur')),
                  DropdownMenuItem(value: _LocationChoice.trivandrum, child: Text('Trivandrum / TVM')),
                  DropdownMenuItem(value: _LocationChoice.other, child: Text('Other location')),
                ],
                onChanged: (choice) {
                  if (choice == null) return;
                  setState(() {
                    _locations[index] = choice;
                    if (choice == _LocationChoice.other) {
                      _customFields.putIfAbsent(index, _CustomRouteFields.new);
                    }
                  });
                },
              ),
            ),
          ),
          if (_locations[index] == _LocationChoice.other && fields != null) ...[
            TextField(
              key: ValueKey('import-from-$index'),
              controller: fields.from,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'From location'),
            ),
            TextField(
              key: ValueKey('import-to-$index'),
              controller: fields.to,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'To / visiting place'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Add return ticket'),
              subtitle: const Text('Return date can be edited on the ticket.'),
              value: fields.includeReturn,
              onChanged: (value) => setState(() => fields.includeReturn = value ?? false),
            ),
            const Text(
              'Update all synced devices first; older versions may delete custom visits.',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _missingDetails(PlanImportDraft draft) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Choose the missing details before reviewing the plan.'),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        if (draft.needsYear) ...[
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('import-year'),
            controller: _yearController,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: const InputDecoration(
              labelText: 'Year for dates missing a year',
              hintText: 'e.g. 2026',
            ),
          ),
        ],
        if (draft.needsMonth) ...[
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Month for dates missing a month'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                key: const ValueKey('import-month'),
                value: _month,
                hint: const Text('Choose month'),
                isExpanded: true,
                isDense: true,
                items: [
                  for (var i = 0; i < _monthLabels.length; i++)
                    DropdownMenuItem(value: i + 1, child: Text(_monthLabels[i])),
                ],
                onChanged: (month) => setState(() => _month = month),
              ),
            ),
          ),
        ],
        if (draft.needsLocations) ...[
          const SizedBox(height: 14),
          const Text(
            'Select a location for each visit below. For another place, enter its From and To route.',
          ),
          for (var i = 0; i < draft.entries.length; i++)
            if (draft.entries[i].city == null) _locationPicker(i, draft.entries[i]),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return AlertDialog(
      title: Text(draft == null ? 'Import monthly tour plan' : 'Complete import details'),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: draft != null
            ? _missingDetails(draft)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste visit dates and doctor names. Headings are optional; you can fill in missing details next.',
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
        if (draft != null)
          TextButton(
            onPressed: () => setState(() {
              _draft = null;
              _error = null;
            }),
            child: const Text('Back'),
          ),
        FilledButton.icon(
          onPressed: draft == null ? _review : _completeDetails,
          icon: const Icon(Icons.fact_check_outlined),
          label: Text(draft == null ? 'Review import' : 'Continue to review'),
        ),
      ],
    );
  }
}
