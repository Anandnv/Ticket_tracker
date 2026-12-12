import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import 'models.dart';
import 'travel_resolution.dart';

/// Edits a visit while keeping its controllers alive until the route exits.
class VisitEditorDialog extends StatefulWidget {
  const VisitEditorDialog({super.key, this.initial, this.doctors = const [], this.doctorAliases = const [], this.locationAliases = const [], this.onDoctorAlias});

  final CampVisit? initial;
  final List<DoctorRecord> doctors;
  final List<DoctorAlias> doctorAliases;
  final List<LocationAlias> locationAliases;
  final void Function(DoctorAlias)? onDoctorAlias;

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
  DoctorRecord? _chosenDoctor;
  bool _keepNewDoctor = false;
  String? _aliasRaw;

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
    if (initial?.doctorId != null) _chosenDoctor = widget.doctors.where((d) => d.id == initial!.doctorId).firstOrNull;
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
    final resolver = DoctorResolver(doctors: widget.doctors, aliases: widget.doctorAliases);
    final suggestion = resolver.resolve(doctor);
    final selected = _chosenDoctor ?? (doctorKey(doctor) == doctorKey(widget.initial?.doctor ?? '') && widget.initial?.doctorId != null
        ? DoctorRecord(id: widget.initial!.doctorId!, name: doctor) : suggestion.doctor);
    final candidates = suggestion.candidates.where((d) => d.id != selected?.id).toList();
    String? error;
    if (doctor.isEmpty || doctor.contains('|')) {
      error = 'Enter a doctor name without the | character.';
    } else if (_useManualRoute && (from.isEmpty || to.isEmpty)) {
      error = 'Enter both From and To locations.';
    } else if (_useManualRoute && from.toUpperCase() == to.toUpperCase()) {
      error = 'From and To locations must be different.';
    } else if (selected == null && candidates.isNotEmpty && !_keepNewDoctor) {
      error = 'Choose an existing doctor or explicitly keep this as a distinct new doctor.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final initial = widget.initial;
    final campaign = initial?.isCampaignRoute == true && _useManualRoute;
    final sameLocation = campaign && from.toUpperCase() == initial!.travelFrom?.toUpperCase() && to.toUpperCase() == initial.stationLabel.toUpperCase();
    final location = campaign ? LocationResolver(aliases: widget.locationAliases).resolve(sameLocation ? (initial!.originalLocation ?? initial.placeLabel) : to) : null;
    final chosenId = selected?.id ?? (widget.doctors.isNotEmpty ? legacyDoctorId(doctor) : initial?.doctorId);
    final chosenName = selected?.name ?? doctor;
    if (selected != null && _aliasRaw != null && doctorKey(_aliasRaw!) != doctorKey(selected.name)) widget.onDoctorAlias?.call(DoctorAlias(alias: _aliasRaw!, doctorId: selected.id));
    if (campaign && sameLocation) {
      Navigator.of(context).pop(CampVisit(doctor: chosenName, doctorId: chosenId, date: dateOnly(_selectedDate), city: CampCity.custom,
        customPlace: initial!.customPlace, travelFrom: initial.travelFrom, includeReturn: _includeReturn, originalLocation: initial.originalLocation,
        stationCode: initial.stationCode, locationStatus: initial.locationStatus, locationConfirmed: initial.locationConfirmed));
      return;
    }
    if (campaign && location != null) {
      final code = location.stationCode;
      if (code == 'TCR' || code == 'TVC') {
        Navigator.of(context).pop(CampVisit(doctor: chosenName, doctorId: chosenId, date: dateOnly(_selectedDate), city: code == 'TCR' ? CampCity.thrissur : CampCity.trivandrum, originalLocation: to));
        return;
      }
      Navigator.of(context).pop(CampVisit(doctor: chosenName, doctorId: chosenId, date: dateOnly(_selectedDate), city: CampCity.custom,
        customPlace: location.location, travelFrom: from, includeReturn: _includeReturn, originalLocation: to,
        stationCode: code, locationStatus: location.status, locationConfirmed: location.source == 'confirmed'));
      return;
    }
    Navigator.of(context).pop(
      CampVisit(
        doctor: chosenName, doctorId: chosenId, date: dateOnly(_selectedDate),
        city: _useManualRoute ? CampCity.custom : _selectedCity,
        customPlace: _useManualRoute ? to : null,
        travelFrom: _useManualRoute ? from : null,
        includeReturn: _useManualRoute && _includeReturn,
        originalLocation: _useManualRoute ? null : (initial?.originalLocation),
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
              onChanged: (_) => setState(() { _chosenDoctor = null; _keepNewDoctor = false; _aliasRaw = null; }),
              decoration: const InputDecoration(
                labelText: 'Doctor name',
                prefixText: 'Dr. ',
              ),
            ),
            if (widget.doctors.isNotEmpty && _chosenDoctor == null) ...[
              for (final d in DoctorResolver(doctors: widget.doctors, aliases: widget.doctorAliases).resolve(_doctorController.text).candidates)
                ActionChip(label: Text('Use ${doctorDisplay(d.name)}'), onPressed: () => setState(() { _aliasRaw = _doctorController.text; _chosenDoctor = d; _doctorController.text = d.name; _keepNewDoctor = false; })),
              if (DoctorResolver(doctors: widget.doctors, aliases: widget.doctorAliases).resolve(_doctorController.text).candidates.isNotEmpty)
                CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('Keep as a distinct new doctor'), value: _keepNewDoctor, onChanged: (value) => setState(() => _keepNewDoctor = value ?? false)),
            ],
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
