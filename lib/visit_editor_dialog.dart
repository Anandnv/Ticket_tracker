import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import 'models.dart';

/// Edits a visit while keeping its controllers alive until the route exits.
class VisitEditorDialog extends StatefulWidget {
  const VisitEditorDialog({super.key, this.initial});

  final CampVisit? initial;

  @override
  State<VisitEditorDialog> createState() => _VisitEditorDialogState();
}

class _VisitEditorDialogState extends State<VisitEditorDialog> {
  late final TextEditingController _doctorController;
  late final TextEditingController _fromController;
  late final TextEditingController _toController;
  late DateTime _selectedDate;
  late CampCity _selectedCity;
  late bool _useManualRoute;
  late bool _includeReturn;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _doctorController = TextEditingController(text: initial?.doctor ?? '');
    _fromController = TextEditingController(text: initial?.travelFrom ?? 'TIR');
    _toController = TextEditingController(
      text: initial == null ? '' : initial.stationLabel,
    );
    _selectedDate = initial?.date ?? dateOnly(DateTime.now());
    _selectedCity = initial?.city == CampCity.trivandrum
        ? CampCity.trivandrum
        : CampCity.thrissur;
    _useManualRoute = initial == null || initial.isManualRoute;
    _includeReturn = initial?.includeReturn ?? false;
  }

  @override
  void dispose() {
    _doctorController.dispose();
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (!mounted || date == null) return;
    setState(() => _selectedDate = dateOnly(date));
  }

  void _save() {
    final doctor = normalizeDoctorName(_doctorController.text);
    final from = normalizeLocation(_fromController.text);
    final to = normalizeLocation(_toController.text);
    String? error;
    if (doctor.isEmpty || doctor.contains('|')) {
      error = 'Enter a doctor name without the | character.';
    } else if (_useManualRoute && (from.isEmpty || to.isEmpty)) {
      error = 'Enter both From and To locations.';
    } else if (_useManualRoute && from.toUpperCase() == to.toUpperCase()) {
      error = 'From and To locations must be different.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(
      CampVisit(
        doctor: doctor,
        date: dateOnly(_selectedDate),
        city: _useManualRoute ? CampCity.custom : _selectedCity,
        customPlace: _useManualRoute ? to : null,
        travelFrom: _useManualRoute ? from : null,
        includeReturn: _useManualRoute && _includeReturn,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Add a camp visit' : 'Edit camp visit'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _doctorController,
              textCapitalization: TextCapitalization.words,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Doctor name',
                prefixText: 'Dr. ',
              ),
            ),
            const SizedBox(height: 8),
            const Text('Visit date'),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(DateFormat('EEE, d MMM yyyy').format(_selectedDate)),
            ),
            if (widget.initial != null && !widget.initial!.isManualRoute)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use a custom route'),
                subtitle: const Text('Changing the route may reset related ticket status.'),
                value: _useManualRoute,
                onChanged: (value) => setState(() => _useManualRoute = value),
              ),
            if (_useManualRoute) ...[
              TextField(
                controller: _fromController,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'From location'),
              ),
              TextField(
                controller: _toController,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'To / visiting place'),
              ),
              if (widget.initial != null)
                const Text('Changing the route or date may reset affected ticket status.'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Add return ticket'),
                subtitle: const Text('Return date initially matches the visit; edit it on the ticket.'),
                value: _includeReturn,
                onChanged: (value) => setState(() => _includeReturn = value ?? false),
              ),
              const Text(
                'Update all synced devices first; older versions may delete custom visits.',
                style: TextStyle(fontSize: 11),
              ),
            ] else ...[
              const SizedBox(height: 14),
              InputDecorator(
                decoration: const InputDecoration(labelText: 'Camp location'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<CampCity>(
                    value: _selectedCity,
                    isExpanded: true,
                    isDense: true,
                    items: [CampCity.thrissur, CampCity.trivandrum]
                        .map((city) => DropdownMenuItem(
                              value: city,
                              child: Text('${city.label} (${city.station})'),
                            ))
                        .toList(),
                    onChanged: (city) {
                      if (city != null) setState(() => _selectedCity = city);
                    },
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save visit'),
        ),
      ],
    );
  }
}
