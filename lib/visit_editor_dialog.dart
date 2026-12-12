import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'models.dart';

/// Edits a visit while keeping the text controller alive until the route exits.
class VisitEditorDialog extends StatefulWidget {
  const VisitEditorDialog({super.key, this.initial});

  final CampVisit? initial;

  @override
  State<VisitEditorDialog> createState() => _VisitEditorDialogState();
}

class _VisitEditorDialogState extends State<VisitEditorDialog> {
  late final TextEditingController _doctorController;
  late DateTime _selectedDate;
  late CampCity _selectedCity;

  @override
  void initState() {
    super.initState();
    _doctorController = TextEditingController(text: widget.initial?.doctor ?? '');
    _selectedDate = widget.initial?.date ?? dateOnly(DateTime.now());
    _selectedCity = widget.initial?.city ?? CampCity.thrissur;
  }

  @override
  void dispose() {
    _doctorController.dispose();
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
    if (doctor.isEmpty) return;
    Navigator.of(context).pop(
      CampVisit(
        doctor: doctor,
        date: dateOnly(_selectedDate),
        city: _selectedCity,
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
          children: [
            TextField(
              controller: _doctorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Doctor name',
                prefixText: 'Dr. ',
              ),
            ),
            const SizedBox(height: 14),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Camp location'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<CampCity>(
                  value: _selectedCity,
                  isExpanded: true,
                  isDense: true,
                  items: CampCity.values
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
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(DateFormat('EEE, d MMM yyyy').format(_selectedDate)),
            ),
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
