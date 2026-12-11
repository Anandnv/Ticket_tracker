import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const KarunyaTravelApp());

// ── Domain models and route planner ─────────────────────────────────────────

enum CampCity { thrissur, trivandrum }

extension CampCityLabel on CampCity {
  String get label => this == CampCity.thrissur ? 'Thrissur' : 'Trivandrum';
  String get station => this == CampCity.thrissur ? 'TCR' : 'TVC';
}

class CampVisit {
  const CampVisit({required this.doctor, required this.date, required this.city});
  final String doctor;
  final DateTime date;
  final CampCity city;

  Map<String, dynamic> toJson() => {
        'doctor': doctor,
        'date': date.toIso8601String(),
        'city': city.name,
      };

  factory CampVisit.fromJson(Map<String, dynamic> json) => CampVisit(
        doctor: json['doctor'] as String,
        date: DateTime.parse(json['date'] as String),
        city: CampCity.values.firstWhere((c) => c.name == json['city']),
      );
}

class TicketLeg {
  const TicketLeg({
    required this.id,
    required this.doctor,
    required this.from,
    required this.to,
    required this.suggestedDate,
    required this.campCity,
    required this.campDate,
    required this.kind,
  });

  final String id;
  final String doctor;
  final String from;
  final String to;
  final DateTime suggestedDate;
  final CampCity campCity;
  final DateTime campDate;
  final String kind;
}

/// Visits on consecutive calendar days belong to one trip. A gap of more than
/// one day closes the trip back to Tirur; the next trip starts in Tirur.
List<TicketLeg> buildTicketLegs(List<CampVisit> visits) {
  final byDoctor = <String, List<CampVisit>>{};
  for (final visit in visits) {
    byDoctor.putIfAbsent(visit.doctor, () => []).add(visit);
  }

  final result = <TicketLeg>[];
  for (final entry in byDoctor.entries) {
    final ordered = [...entry.value]..sort((a, b) => a.date.compareTo(b.date));
    if (ordered.isEmpty) continue;

    var trip = <CampVisit>[];
    void finishTrip() {
      if (trip.isEmpty) return;
      var current = 'TIR';
      CampVisit? previous;
      for (final visit in trip) {
        final destination = visit.city.station;
        if (current != destination) {
          // If travelling between two camp cities, suggest travel on the day
          // of the preceding camp. The user can edit this date before booking.
          final suggested = current == 'TIR' || previous == null
              ? visit.date
              : previous.date;
          result.add(TicketLeg(
            id: '${entry.key}|${current}-$destination|${visit.date.toIso8601String().substring(0, 10)}',
            doctor: entry.key,
            from: current,
            to: destination,
            suggestedDate: suggested,
            campCity: visit.city,
            campDate: visit.date,
            kind: current == 'TIR' ? 'To camp' : 'Between camps',
          ));
          current = destination;
        }
        previous = visit;
      }
      if (current != 'TIR' && previous != null) {
        result.add(TicketLeg(
          id: '${entry.key}|$current-TIR|${previous.date.toIso8601String().substring(0, 10)}',
          doctor: entry.key,
          from: current,
          to: 'TIR',
          suggestedDate: previous.date,
          campCity: previous.city,
          campDate: previous.date,
          kind: 'Return to Tirur',
        ));
      }
      trip = [];
    }

    for (final visit in ordered) {
      if (trip.isNotEmpty) {
        final days = visit.date.difference(trip.last.date).inDays;
        if (days > 1) finishTrip();
      }
      trip.add(visit);
    }
    finishTrip();
  }

  result.sort((a, b) {
    final byDate = a.suggestedDate.compareTo(b.suggestedDate);
    return byDate != 0 ? byDate : a.doctor.compareTo(b.doctor);
  });
  return result;
}

// ── Sample plan from the supplied December tour schedule ─────────────────────

List<CampVisit> decemberDemo() => [
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur),
      CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 4), city: CampCity.trivandrum),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 10), city: CampCity.thrissur),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musthafa', date: DateTime(2026, 12, 11), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 17), city: CampCity.thrissur),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Musthafa', date: DateTime(2026, 12, 21), city: CampCity.trivandrum),
      CampVisit(doctor: 'Tahsin', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 22), city: CampCity.thrissur),
      CampVisit(doctor: 'Musafir', date: DateTime(2026, 12, 29), city: CampCity.trivandrum),
    ];

// Parses the supplied text style. It deliberately returns visits for review;
// imports are not silently saved as final schedules.
List<CampVisit> parseTourPlan(String text) {
  final monthMatch = RegExp(r'VISIT\s+([A-Za-z]+)\s+(20\d{2})', caseSensitive: false).firstMatch(text);
  if (monthMatch == null) throw const FormatException('Could not find a heading like “VISIT DECEMBER 2026”.');
  final month = _monthNumber(monthMatch.group(1)!);
  final year = int.parse(monthMatch.group(2)!);
  CampCity? currentCity;
  final visits = <CampVisit>[];
  final visitLine = RegExp(
    r'Visit\s*#?\s*\d+\s*:\s*(?:[A-Za-z]+\s+)?(\d{1,2})(?:st|nd|rd|th)?(?:\s*\([^)]*\))?\s*[-–]\s*(.*)',
    caseSensitive: false,
  );
  final doctorPattern = RegExp(r'Dr\.?\s+([A-Za-z]+)', caseSensitive: false);

  for (final rawLine in const LineSplitter().convert(text)) {
    final line = rawLine.trim();
    final lower = line.toLowerCase();
    if (lower.contains('thrissur') || lower.contains('trissur')) {
      currentCity = CampCity.thrissur;
      continue;
    }
    if (RegExp(r'\btvm\b').hasMatch(lower) || lower.contains('trivandrum')) {
      currentCity = CampCity.trivandrum;
      continue;
    }
    final match = visitLine.firstMatch(line);
    if (match == null || currentCity == null) continue;
    final day = int.parse(match.group(1)!);
    final doctors = doctorPattern
        .allMatches(match.group(2)!)
        .map((m) => _titleCase(m.group(1)!))
        .toSet();
    for (final doctor in doctors) {
      visits.add(CampVisit(doctor: doctor, date: DateTime(year, month, day), city: currentCity));
    }
  }
  if (visits.isEmpty) throw const FormatException('No visits found. Check that city headings and “Visit #” lines are included.');
  return visits;
}

int _monthNumber(String value) {
  final month = value.toLowerCase().substring(0, 3);
  const months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
  final result = months[month];
  if (result == null) throw FormatException('Unknown month: $value');
  return result;
}

String _titleCase(String value) => value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1).toLowerCase()}';

// ── App shell ────────────────────────────────────────────────────────────────

class KarunyaTravelApp extends StatelessWidget {
  const KarunyaTravelApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Karunya Camp Travel Desk',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0d8178), brightness: Brightness.light),
          scaffoldBackgroundColor: const Color(0xfff5f7f8),
          cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          appBarTheme: const AppBarTheme(backgroundColor: Color(0xfff5f7f8), surfaceTintColor: Colors.transparent),
        ),
        home: const TravelHome(),
      );
}

class TravelHome extends StatefulWidget {
  const TravelHome({super.key});
  @override
  State<TravelHome> createState() => _TravelHomeState();
}

class _TravelHomeState extends State<TravelHome> {
  int _tab = 0;
  List<CampVisit> _visits = [];
  Map<String, bool> _booked = {};
  Map<String, String> _dateOverrides = {};
  bool _loading = true;
  bool _pendingOnly = false;
  final _prefsKey = 'karunya.travel.v1';

  List<TicketLeg> get _legs => buildTicketLegs(_visits);
  int get _pendingCount => _legs.where((t) => !(_booked[t.id] ?? false)).length;
  int get _bookedCount => _legs.length - _pendingCount;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) {
      _visits = decemberDemo();
    } else {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _visits = (data['visits'] as List).map((e) => CampVisit.fromJson(Map<String, dynamic>.from(e))).toList();
        _booked = Map<String, bool>.from(data['booked'] as Map? ?? {});
        _dateOverrides = Map<String, String>.from(data['dates'] as Map? ?? {});
      } catch (_) {
        _visits = decemberDemo();
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode({
      'visits': _visits.map((v) => v.toJson()).toList(),
      'booked': _booked,
      'dates': _dateOverrides,
    }));
  }

  DateTime _dateFor(TicketLeg leg) => DateTime.tryParse(_dateOverrides[leg.id] ?? '') ?? leg.suggestedDate;

  Future<void> _setBooked(TicketLeg leg, bool value) async {
    setState(() => _booked[leg.id] = value);
    await _save();
  }

  Future<void> _changeDate(TicketLeg leg) async {
    final date = await showDatePicker(
      context: context,
      initialDate: _dateFor(leg),
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
      helpText: 'Set train travel date',
    );
    if (date == null) return;
    setState(() => _dateOverrides[leg.id] = date.toIso8601String());
    await _save();
  }

  Future<void> _editVisit({int? index, CampVisit? initial}) async {
    final doctorController = TextEditingController(text: initial?.doctor ?? '');
    var selectedDate = initial?.date ?? DateTime.now();
    var selectedCity = initial?.city ?? CampCity.thrissur;
    final result = await showDialog<CampVisit>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refreshDialog) => AlertDialog(
        title: Text(initial == null ? 'Add a camp visit' : 'Edit camp visit'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: doctorController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Doctor name', prefixText: 'Dr. '),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<CampCity>(
              value: selectedCity,
              decoration: const InputDecoration(labelText: 'Camp location'),
              items: CampCity.values.map((city) => DropdownMenuItem(value: city, child: Text(city.label))).toList(),
              onChanged: (city) { if (city != null) refreshDialog(() => selectedCity = city); },
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final date = await showDatePicker(context: dialogContext, initialDate: selectedDate, firstDate: DateTime(2024), lastDate: DateTime(2035));
                if (date != null) refreshDialog(() => selectedDate = date);
              },
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(DateFormat('EEE, d MMM yyyy').format(selectedDate)),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final doctor = doctorController.text.trim().replaceFirst(RegExp(r'^(Dr\.?\s*)', caseSensitive: false), '');
              if (doctor.isEmpty) return;
              Navigator.pop(dialogContext, CampVisit(doctor: doctor, date: selectedDate, city: selectedCity));
            },
            child: const Text('Save visit'),
          ),
        ],
      )),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _visits.add(result);
      } else {
        _visits[index] = result;
      }
      _visits.sort((a, b) => a.date.compareTo(b.date));
    });
    await _save();
  }

  Future<void> _deleteVisit(CampVisit visit) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove visit?'),
        content: Text('Remove Dr. ${visit.doctor} from the ${visit.city.label} camp on ${DateFormat('d MMM yyyy').format(visit.date)}? Tickets will be recalculated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep visit')),
          FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (remove != true) return;
    setState(() => _visits.remove(visit));
    await _save();
  }

  Future<void> _importPlan() async {
    final controller = TextEditingController();
    final imported = await showDialog<List<CampVisit>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import monthly tour plan'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: controller,
            maxLines: 12,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Paste the tour plan here…',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: () {
              try {
                final visits = parseTourPlan(controller.text);
                Navigator.pop(context, visits);
              } on FormatException catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
              }
            },
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Review import'),
          ),
        ],
      ),
    );
    if (imported == null || !mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Review ${imported.length} doctor visits'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: ListView.separated(
            itemCount: imported.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final v = imported[i];
              return ListTile(
                dense: true,
                title: Text('Dr. ${v.doctor} · ${v.city.label}'),
                subtitle: Text(DateFormat('EEE, d MMM yyyy').format(v.date)),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Go back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Use this plan')),
        ],
      ),
    );
    if (accepted == true) {
      setState(() {
        _visits = imported;
        _booked = {};
        _dateOverrides = {};
        _tab = 0;
      });
      await _save();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final title = ['Overview', 'Ticket checklist', 'Tour plan'][_tab];
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const Text('KARUNYA HRUDAYALAYA  ·  SWIZTON MEDCARE', style: TextStyle(fontSize: 9, letterSpacing: 1.1, fontWeight: FontWeight.w600, color: Color(0xff647381))),
        ]),
        actions: [
          IconButton(tooltip: 'Import tour plan', onPressed: _importPlan, icon: const Icon(Icons.file_upload_outlined)),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(child: IndexedStack(index: _tab, children: [_overview(), _tickets(), _plan()])),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Overview'),
          NavigationDestination(icon: Icon(Icons.train_outlined), selectedIcon: Icon(Icons.train), label: 'Tickets'),
          NavigationDestination(icon: Icon(Icons.event_note_outlined), selectedIcon: Icon(Icons.event_note), label: 'Tour plan'),
        ],
      ),
    );
  }

  Widget _overview() {
    final upcoming = _legs.where((t) => !(_booked[t.id] ?? false)).take(4).toList();
    final monthLabel = _visits.isEmpty ? 'No plan imported' : DateFormat('MMMM yyyy').format(_visits.first.date);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(colors: [Color(0xff0c625d), Color(0xff15988a)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('MONTHLY TRAVEL PLAN', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Text(monthLabel, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          Row(children: [
            _heroMetric('${_visits.length}', 'camp visits'),
            const SizedBox(width: 24),
            _heroMetric('${_legs.length}', 'train tickets'),
          ]),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
            onPressed: _importPlan,
            icon: const Icon(Icons.add),
            label: const Text('Import / replace plan'),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: _statCard('Pending', '$_pendingCount', Icons.pending_actions, const Color(0xffb45d14))),
        const SizedBox(width: 12),
        Expanded(child: _statCard('Booked', '$_bookedCount', Icons.task_alt, const Color(0xff0c8178))),
      ]),
      const SizedBox(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('Needs attention', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        TextButton(onPressed: () => setState(() => _tab = 1), child: const Text('All tickets')),
      ]),
      if (upcoming.isEmpty)
        const _EmptyState(icon: Icons.celebration_outlined, title: 'All tickets booked', subtitle: 'Nothing is waiting for a booking right now.')
      else
        ...upcoming.map((leg) => _ticketCard(leg, compact: true)),
      const SizedBox(height: 12),
      Card(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.notifications_active_outlined, color: Color(0xff0d8178)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Daily reminders', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Pending tickets will stay visible here. Device notifications and shared manager sync are the next integration step.', style: TextStyle(color: Colors.blueGrey.shade700, height: 1.35, fontSize: 12)),
          ])),
        ]),
      )),
    ]);
  }

  Widget _heroMetric(String value, String label) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]);

  Widget _statCard(String label, String value, IconData icon, Color color) => Card(child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(children: [
          CircleAvatar(backgroundColor: color.withValues(alpha: .12), foregroundColor: color, child: Icon(icon, size: 20)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 21)),
          ])),
        ]),
      ));

  Widget _tickets() {
    final shown = _legs.where((leg) => !_pendingOnly || !(_booked[leg.id] ?? false)).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Row(children: [
          Expanded(child: Text('${shown.length} journey${shown.length == 1 ? '' : 's'} · ${_pendingCount} pending', style: TextStyle(color: Colors.blueGrey.shade700, fontWeight: FontWeight.w600))),
          FilterChip(
            label: const Text('Pending only'),
            selected: _pendingOnly,
            onSelected: (v) => setState(() => _pendingOnly = v),
          ),
        ]),
      ),
      Expanded(
        child: shown.isEmpty
            ? const _EmptyState(icon: Icons.train_outlined, title: 'No tickets in this view', subtitle: 'Import a tour plan or switch off Pending only.')
            : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
                for (final leg in shown) _ticketCard(leg),
              ]),
      ),
    ]);
  }

  Widget _ticketCard(TicketLeg leg, {bool compact = false}) {
    final booked = _booked[leg.id] ?? false;
    final travelDate = _dateFor(leg);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Dr. ${leg.doctor}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: booked ? const Color(0xffe3f4ed) : const Color(0xfffff0dc), borderRadius: BorderRadius.circular(30)),
              child: Text(booked ? 'BOOKED' : 'PENDING', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: booked ? const Color(0xff16704e) : const Color(0xffa3510b))),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _stationPill(leg.from),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 9), child: Icon(Icons.arrow_forward, size: 17, color: Color(0xff647381))),
            _stationPill(leg.to),
            const Spacer(),
            Text(leg.kind, style: TextStyle(fontSize: 10, color: Colors.blueGrey.shade600)),
          ]),
          const SizedBox(height: 9),
          Row(children: [
            const Icon(Icons.calendar_month_outlined, size: 16, color: Color(0xff61717c)),
            const SizedBox(width: 5),
            Text(DateFormat('EEE, d MMM yyyy').format(travelDate), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Edit train travel date',
              onPressed: () => _changeDate(leg),
              icon: const Icon(Icons.edit_calendar_outlined, size: 17),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _setBooked(leg, !booked),
              icon: Icon(booked ? Icons.undo : Icons.check_circle_outline, size: 17),
              label: Text(booked ? 'Undo' : 'Mark booked'),
            ),
          ]),
          if (leg.kind == 'Between camps')
            Text('Next camp: ${leg.campCity.label} · ${DateFormat('d MMM').format(leg.campDate)}', style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade600)),
          if (!compact && !booked)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('Suggested date—confirm against the train timetable.', style: TextStyle(fontSize: 10, color: Colors.orange.shade900)),
            ),
        ]),
      ),
    );
  }

  Widget _stationPill(String station) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: const Color(0xffedf4f5), borderRadius: BorderRadius.circular(9)),
        child: Text(station, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5)),
      );

  Widget _plan() {
    final sorted = [..._visits]..sort((a, b) => a.date.compareTo(b.date));
    final groups = <String, List<CampVisit>>{};
    for (final visit in sorted) {
      final key = DateFormat('yyyy-MM-dd').format(visit.date);
      groups.putIfAbsent(key, () => []).add(visit);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      Card(child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Tour plan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text('Imported visits, grouped by camp date.', style: TextStyle(fontSize: 12, color: Color(0xff60717c))),
          ])),
          IconButton(tooltip: 'Add visit', onPressed: () => _editVisit(), icon: const Icon(Icons.add_circle_outline)),
          FilledButton.tonalIcon(onPressed: _importPlan, icon: const Icon(Icons.upload_file), label: const Text('Import')),
        ]),
      )),
      const SizedBox(height: 10),
      if (groups.isEmpty) const _EmptyState(icon: Icons.event_busy, title: 'No visits yet', subtitle: 'Import a monthly plan to get started.'),
      ...groups.entries.map((entry) {
        final day = DateTime.parse(entry.key);
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 45,
                  height: 48,
                  decoration: BoxDecoration(color: const Color(0xffe6f3f1), borderRadius: BorderRadius.circular(12)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(DateFormat('d').format(day), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xff0d8178))),
                    Text(DateFormat('MMM').format(day).toUpperCase(), style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xff0d8178))),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(DateFormat('EEEE').format(day), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(entry.value.first.city.label, style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12)),
                ])),
                const Icon(Icons.location_on_outlined, color: Color(0xff0d8178)),
              ]),
              const Divider(height: 22),
              Column(children: entry.value.map((v) {
                final index = _visits.indexOf(v);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const CircleAvatar(radius: 16, child: Icon(Icons.person_outline, size: 17)),
                  title: Text('Dr. ${v.doctor}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: Text(v.city.label, style: const TextStyle(fontSize: 11)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'Edit visit', visualDensity: VisualDensity.compact, onPressed: () => _editVisit(index: index, initial: v), icon: const Icon(Icons.edit_outlined, size: 18)),
                    IconButton(tooltip: 'Delete visit', visualDensity: VisualDensity.compact, onPressed: () => _deleteVisit(v), icon: const Icon(Icons.delete_outline, size: 18)),
                  ]),
                );
              }).toList()),
            ]),
          ),
        );
      }),
    ]);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 42, color: const Color(0xff91a2aa)),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 5),
          Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 12)),
        ]),
      );
}
