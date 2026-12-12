import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'models.dart';
import 'plan_parser.dart';
import 'travel_ai.dart';
import 'travel_resolution.dart';

const _monthLabels = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

enum _LocationChoice { thrissur, trivandrum, other, preserve }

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
  const PlanImportDialog({super.key, this.aiClient, this.doctors = const [], this.locationAliases = const [], this.doctorAliases = const []});
  final TravelAiClient? aiClient;
  final List<DoctorRecord> doctors;
  final List<LocationAlias> locationAliases;
  final List<DoctorAlias> doctorAliases;

  @override
  State<PlanImportDialog> createState() => _PlanImportDialogState();
}

class _PlanImportDialogState extends State<PlanImportDialog> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _yearController = TextEditingController();
  final Map<int, _LocationChoice> _locations = {};
  final Map<int, _CustomRouteFields> _customFields = {};
  final Map<int, DoctorRecord> _doctorChoices = {};
  final Map<int, TextEditingController> _newDoctors = {};
  final Set<int> _newDoctorSelected = {};
  final Map<int, LocationResolution> _resolvedLocations = {};
  final Map<int, DateTime> _confirmedDates = {};
  PlanImportDraft? _draft;
  int? _month;
  String? _error;
  bool _aiBusy = false;

  @override
  void dispose() {
    _controller.dispose();
    _yearController.dispose();
    for (final fields in _customFields.values) { fields.dispose(); }
    for (final controller in _newDoctors.values) { controller.dispose(); }
    super.dispose();
  }

  HybridImportService get _hybrid => HybridImportService(doctors: widget.doctors, locationAliases: widget.locationAliases, doctorAliases: widget.doctorAliases);

  void _showDraft(PlanImportDraft raw) {
    final draft = _hybrid.prepare(raw);
    if (draft.needsDetails) {
      FocusScope.of(context).unfocus();
      setState(() {
        _draft = draft;
        _locations.clear();
        _doctorChoices.clear();
        _newDoctorSelected.clear();
        for (final controller in _newDoctors.values) { controller.dispose(); }
        _newDoctors.clear();
        _resolvedLocations.clear();
        _confirmedDates.clear();
        for (final fields in _customFields.values) { fields.clear(); }
        _yearController.clear();
        _month = null;
        _error = null;
      });
    } else {
      Navigator.of(context).pop(draft.resolve());
    }
  }

  Future<void> _useAi({String? localError}) async {
    final client = widget.aiClient;
    if (client == null || !client.isAvailable) {
      if (localError != null) setState(() => _error = localError);
      return;
    }
    setState(() { _aiBusy = true; _error = null; });
    try {
      final draft = await _hybrid.understand(_controller.text, client);
      if (!mounted) return;
      _showDraft(draft);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '${localError == null ? 'AI could not interpret this text.' : localError}\nAI interpretation currently unavailable. Edit the text or add visits manually.');
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  Future<void> _review() async {
    try {
      _showDraft(analyzeTourPlan(_controller.text));
    } on FormatException catch (error) {
      if (widget.aiClient?.isAvailable == true) { await _useAi(localError: error.message); }
      else { setState(() => _error = error.message); }
    }
  }

  void _completeDetails() {
    try {
      final draft = _draft!;
      final chosenDoctors = <int, DoctorRecord>{..._doctorChoices};
      for (final entry in _newDoctors.entries) {
        if (_newDoctorSelected.contains(entry.key) && chosenDoctors[entry.key] == null && entry.value.text.trim().isNotEmpty) {
          final name = normalizeDoctorName(entry.value.text);
          if (name.isNotEmpty) chosenDoctors[entry.key] = _newDoctor(name);
        }
      }
      final resolved = <int, LocationResolution>{..._resolvedLocations};
      final locationAliases = <LocationAlias>[];
      final doctorAliases = <DoctorAlias>[];
      for (var i = 0; i < draft.entries.length; i++) {
        final entry = draft.entries[i];
        final raw = entry.originalLocation;
        final choice = _locations[i];
        if (raw != null && choice == _LocationChoice.preserve) {
          final status = entry.locationResolution?.status == CampaignLocationStatus.outside ? CampaignLocationStatus.outside : CampaignLocationStatus.unknown;
          resolved[i] = LocationResolution(original: raw, location: raw, status: status, source: 'confirmed');
          locationAliases.add(LocationAlias(alias: raw, location: raw, status: status));
        } else if (raw != null && (choice == _LocationChoice.thrissur || choice == _LocationChoice.trivandrum)) {
          final code = choice == _LocationChoice.thrissur ? 'TCR' : 'TVC';
          final station = stationByCode(code)!;
          locationAliases.add(LocationAlias(alias: raw, location: station.name, stationCode: code, status: CampaignLocationStatus.verified));
        } else if (raw != null && resolved[i]?.stationCode != null) {
          final r = resolved[i]!;
          locationAliases.add(LocationAlias(alias: raw, location: r.location, stationCode: r.stationCode, status: CampaignLocationStatus.verified));
        }
        final doctor = chosenDoctors[i];
        if (doctor != null && doctorKey(entry.doctor) != doctorKey(doctor.name)) {
          doctorAliases.add(DoctorAlias(alias: entry.doctor, doctorId: doctor.id));
        }
      }
      final result = draft.resolve(
        defaultYear: int.tryParse(_yearController.text.trim()), defaultMonth: _month,
        locations: {for (final entry in _locations.entries) if (entry.value == _LocationChoice.thrissur) entry.key: CampCity.thrissur else if (entry.value == _LocationChoice.trivandrum) entry.key: CampCity.trivandrum},
        customRoutes: {for (final entry in _locations.entries) if (entry.value == _LocationChoice.other) entry.key: ManualImportRoute(from: _customFields[entry.key]!.from.text, to: _customFields[entry.key]!.to.text, includeReturn: _customFields[entry.key]!.includeReturn)},
        doctors: chosenDoctors, resolvedLocations: resolved, confirmedDates: _confirmedDates,
        locationAliases: locationAliases, doctorAliases: doctorAliases,
      );
      Navigator.of(context).pop(result);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  DoctorRecord _newDoctor(String name) {
    final base = legacyDoctorId(name);
    var id = base;
    var suffix = 2;
    final ids = widget.doctors.map((d) => d.id).toSet();
    while (ids.contains(id)) { id = '$base-$suffix'; suffix++; }
    return DoctorRecord(id: id, name: name);
  }

  Widget _doctorPicker(int index, PlanImportEntry entry) {
    final resolver = DoctorResolver(doctors: widget.doctors, aliases: widget.doctorAliases);
    final suggestion = resolver.resolve(entry.doctor);
    final records = <String, DoctorRecord>{for (final d in suggestion.candidates) d.id: d, for (final d in widget.doctors) d.id: d};
    final controller = _newDoctors.putIfAbsent(index, () => TextEditingController(text: entry.doctor));
    final value = _newDoctorSelected.contains(index) ? '__new__' : _doctorChoices[index]?.id;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Confirm doctor: ${doctorDisplay(entry.doctor)}', style: const TextStyle(fontWeight: FontWeight.w700)),
        if (suggestion.candidates.isNotEmpty) Text('Possible match: ${suggestion.candidates.map((d) => doctorDisplay(d.name)).join(', ')}', style: const TextStyle(fontSize: 11)),
        DropdownButton<String>(key: ValueKey('import-doctor-$index'), value: value, hint: const Text('Choose existing doctor or create new'), isExpanded: true,
          items: [for (final d in records.values) DropdownMenuItem(value: d.id, child: Text(doctorDisplay(d.name))), const DropdownMenuItem(value: '__new__', child: Text('Create new doctor'))],
          onChanged: (choice) { if (choice == null) return; setState(() { if (choice == '__new__') { _newDoctorSelected.add(index); _doctorChoices.remove(index); } else { _newDoctorSelected.remove(index); _doctorChoices[index] = records[choice]!; } }); }),
        if (_newDoctorSelected.contains(index)) TextField(controller: controller, decoration: const InputDecoration(labelText: 'Confirm new doctor name')),
      ]),
    );
  }

  Widget _datePicker(int index, PlanImportEntry entry) {
    final current = _confirmedDates[index] ?? DateTime(entry.year ?? 2026, entry.month ?? 1, entry.day);
    return Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
      Expanded(child: Text('Verify AI date: ${current.day}/${current.month}/${current.year}', style: const TextStyle(fontSize: 12))),
      TextButton(onPressed: () async {
        final picked = await showDatePicker(context: context, initialDate: current, firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31));
        if (picked != null && mounted) setState(() => _confirmedDates[index] = picked);
      }, child: Text(_confirmedDates.containsKey(index) ? 'Date confirmed' : 'Confirm / edit date')),
    ]));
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
          if (entry.originalLocation != null) Text('Original location: ${entry.originalLocation}', style: const TextStyle(fontSize: 11)),
          InputDecorator(
            decoration: InputDecoration(labelText: '${doctorDisplay(entry.doctor)} · $day'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<_LocationChoice>(
                key: ValueKey('import-location-$index'),
                value: _locations[index],
                hint: const Text('Choose location'),
                isDense: true,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: _LocationChoice.thrissur, child: Text('Thrissur')),
                  const DropdownMenuItem(value: _LocationChoice.trivandrum, child: Text('Trivandrum / TVM')),
                  const DropdownMenuItem(value: _LocationChoice.other, child: Text('Other location')),
                  if (entry.originalLocation != null) const DropdownMenuItem(value: _LocationChoice.preserve, child: Text('Keep original location')),
                ],
                onChanged: (choice) {
                  if (choice == null) return;
                  setState(() {
                    _locations[index] = choice;
                    _resolvedLocations.remove(index);
                    if (choice == _LocationChoice.other) {
                      _customFields.putIfAbsent(index, _CustomRouteFields.new);
                    }
                  });
                },
              ),
            ),
          ),
          if (entry.locationResolution?.candidates.isNotEmpty == true) Wrap(spacing: 6, children: [
            for (final code in entry.locationResolution!.candidates)
              if (stationByCode(code) != null) ActionChip(label: Text('$code — ${stationByCode(code)!.name}'), onPressed: () {
                final station = stationByCode(code)!;
                setState(() { _resolvedLocations[index] = LocationResolution(original: entry.originalLocation ?? station.name, location: station.name, stationCode: code, status: CampaignLocationStatus.verified, source: 'confirmed'); _locations.remove(index); });
              }),
          ]),
          if (_resolvedLocations[index]?.stationCode != null) Text('Selected: ${_resolvedLocations[index]!.stationCode}', style: const TextStyle(fontSize: 11)),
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
        if (draft.warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final warning in draft.warnings.take(4)) Text(warning, style: const TextStyle(fontSize: 11, color: Color(0xff8a4b00))),
          if (draft.warnings.length > 4) const Text('Additional warnings are shown during review.', style: TextStyle(fontSize: 11)),
        ],
        if (widget.aiClient?.isAvailable == true) TextButton.icon(onPressed: _aiBusy ? null : () => _useAi(), icon: const Icon(Icons.auto_awesome), label: const Text('Use AI to interpret')),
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
        if (draft.needsDoctors) ...[
          const SizedBox(height: 14),
          const Text('Confirm doctor identities. Similar names are never merged automatically.'),
          for (var i = 0; i < draft.entries.length; i++)
            if (draft.entries[i].doctorNeedsReview && draft.entries[i].doctorId == null) _doctorPicker(i, draft.entries[i]),
        ],
        if (draft.needsDateReview) ...[
          const SizedBox(height: 14),
          const Text('Confirm dates that could not be verified from the pasted text.'),
          for (var i = 0; i < draft.entries.length; i++)
            if (draft.entries[i].dateNeedsReview) _datePicker(i, draft.entries[i]),
        ],
        if (draft.needsLocations) ...[
          const SizedBox(height: 14),
          const Text('Select a location for each visit below. For another place, enter its From and To route or keep the original name.'),
          for (var i = 0; i < draft.entries.length; i++)
            if (draft.entries[i].city == null && (draft.entries[i].locationResolution == null || draft.entries[i].locationResolution!.requiresReview)) _locationPicker(i, draft.entries[i]),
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
                  if (widget.aiClient?.isAvailable == true) ...[
                    const SizedBox(height: 8),
                    const Text('AI is optional and used only for interpretation. Confirm ambiguous dates, doctors and locations before applying.', style: TextStyle(fontSize: 11)),
                    TextButton.icon(onPressed: _aiBusy ? null : () => _useAi(), icon: const Icon(Icons.auto_awesome), label: const Text('Use AI to interpret')),
                  ],
                  if (_aiBusy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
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
          onPressed: _aiBusy ? null : (draft == null ? _review : _completeDetails),
          icon: const Icon(Icons.fact_check_outlined),
          label: Text(draft == null ? 'Review import' : 'Continue to review'),
        ),
      ],
    );
  }
}
