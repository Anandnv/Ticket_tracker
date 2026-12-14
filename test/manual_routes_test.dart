import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/route_planner.dart';
import 'package:karunya_camp_travel/storage.dart';
import 'package:karunya_camp_travel/supabase_sync.dart';
import 'package:karunya_camp_travel/travel_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  CampVisit manual({bool returnTrip = false}) => CampVisit(
        doctor: 'Anand',
        date: DateTime(2026, 12, 13),
        city: CampCity.custom,
        travelFrom: 'Tirur',
        customPlace: 'Kozhikode',
        includeReturn: returnTrip,
      );

  test('manual one-way visit creates only the requested route', () {
    final legs = buildTicketLegs([manual()]);
    expect(legs.length, 1);
    expect(legs.single.from, 'Tirur');
    expect(legs.single.to, 'Kozhikode');
    expect(legs.single.campPlace, 'Kozhikode');
  });

  test('optional return creates a reverse ticket with an editable date', () {
    final legs = buildTicketLegs([manual(returnTrip: true)]);
    expect(legs.length, 2);
    expect(legs.map((e) => '${e.from} -> ${e.to}'), [
      'Tirur -> Kozhikode',
      'Kozhikode -> Tirur',
    ]);
    expect(legs.last.suggestedDate, DateTime(2026, 12, 13));
    expect(legs.first.id, isNot(legs.last.id));
    final edited = reconcileState(
      newLegs: buildTicketLegs([manual()]),
      previousBooked: {legs.first.id: true, legs.last.id: true},
      previousDateOverrides: {legs.last.id: '2026-12-14'},
    );
    expect(edited.booked[legs.first.id], isTrue);
    expect(edited.booked.containsKey(legs.last.id), isFalse);
    expect(edited.dateOverrides, isEmpty);
  });

  test('manual and imported visits do not merge their routing rules', () {
    final legs = buildTicketLegs([
      manual(),
      CampVisit(doctor: 'Anand', date: DateTime(2026, 12, 14), city: CampCity.thrissur),
    ]);
    expect(legs.map((l) => '${l.from}-${l.to}'), [
      'Tirur-Kozhikode', 'TIR-TCR', 'TCR-TIR',
    ]);
  });

  test('route IDs stay stable when location case or spacing changes', () {
    final original = buildTicketLegs([manual(returnTrip: true)]);
    final updated = buildTicketLegs([
      CampVisit(
        doctor: 'Anand', date: DateTime(2026, 12, 13), city: CampCity.custom,
        travelFrom: ' TIRUR ', customPlace: ' kozhikode ', includeReturn: true,
      ),
    ]);
    expect(updated.map((leg) => leg.id), original.map((leg) => leg.id));
    expect(updated.map((leg) => '${leg.from} -> ${leg.to}'), [
      'TIRUR -> kozhikode', 'kozhikode -> TIRUR',
    ]);
    expect(updated.first.campPlace, 'kozhikode');
    expect(manual(returnTrip: true).sameVisit(CampVisit(
      doctor: 'Anand', date: DateTime(2026, 12, 13), city: CampCity.custom,
      travelFrom: ' TIRUR ', customPlace: ' kozhikode ', includeReturn: true,
    )), isTrue);
  });

  test('manual IDs collapse internal spacing and preserve encoding for special characters', () {
    final date = DateTime(2026, 12, 13);
    final a = CampVisit(doctor: 'Anand', date: date, city: CampCity.custom,
      travelFrom: '  New\t Delhi  ', customPlace: '  Kozhikode\n Junction  ', includeReturn: true);
    final b = CampVisit(doctor: 'Anand', date: date, city: CampCity.custom,
      travelFrom: 'new delhi', customPlace: 'kozhikode junction', includeReturn: true);
    final legs = buildTicketLegs([a]);
    expect(legs.map((leg) => leg.id), buildTicketLegs([b]).map((leg) => leg.id));
    expect(legs.first.id, 'Anand|manual:NEW%20DELHI>KOZHIKODE%20JUNCTION:out|2026-12-13');
    expect(legs.last.id, 'Anand|manual:NEW%20DELHI>KOZHIKODE%20JUNCTION:back|2026-12-13');
    expect(legs.first.from, 'New Delhi');
    expect(legs.first.to, 'Kozhikode Junction');
    final reconciled = reconcileState(newLegs: buildTicketLegs([b]),
      previousBooked: {legs.first.id: true}, previousDateOverrides: {legs.last.id: '2026-12-14'});
    expect(reconciled.booked, {legs.first.id: true});
    expect(reconciled.dateOverrides, {legs.last.id: '2026-12-14'});
    expect(manualTravelLegId('Anand', ' A>B ', ' C|D ', date, 'out'),
      'Anand|manual:A%3EB>C%7CD:out|2026-12-13');
  });

  test('opposite-direction visits on the same day do not share IDs', () {
    final legs = buildTicketLegs([
      manual(returnTrip: true),
      CampVisit(
        doctor: 'Anand', date: DateTime(2026, 12, 13), city: CampCity.custom,
        travelFrom: 'Kozhikode', customPlace: 'Tirur', includeReturn: true,
      ),
    ]);
    expect(legs.map((leg) => leg.id).toSet().length, 4);
  });

  test('local storage and backup round-trip custom visit data', () async {
    SharedPreferences.setMockInitialValues({});
    final visitToSave = manual(returnTrip: true);
    final legs = buildTicketLegs([visitToSave]);
    final state = AppState(
      visits: [visitToSave],
      booked: {legs.first.id: true},
      dateOverrides: {legs.last.id: '2026-12-14'},
    );
    final storage = AppStorage();
    await storage.save(state);
    final loaded = await storage.load();
    final visit = loaded.state.visits.single;
    expect(loaded.status, LoadStatus.loaded);
    expect(visit.travelFrom, 'Tirur');
    expect(visit.placeLabel, 'Kozhikode');
    expect(visit.includeReturn, isTrue);
    expect(loaded.state.booked[legs.first.id], isTrue);
    expect(loaded.state.dateOverrides[legs.last.id], '2026-12-14');
    expect(buildTicketLegs(loaded.state.visits).map((leg) => leg.id),
        legs.map((leg) => leg.id));
    final backup = storage.exportJson(state);
    expect((jsonDecode(backup) as Map)['schemaVersion'], kSchemaVersion);
    expect(storage.importJson(backup).visits.single.includeReturn, isTrue);
  });

  test('workspace sync preserves custom fields and reads old visits', () {
    final old = CampVisit(doctor: 'Suhail', date: DateTime(2026, 12, 3), city: CampCity.thrissur);
    final encoded = encodeWorkspaceVisits([manual(returnTrip: true), old]);
    final decoded = decodeWorkspaceVisits(jsonDecode(jsonEncode(encoded)));
    expect(decoded.first.travelFrom, 'Tirur');
    expect(decoded.first.placeLabel, 'Kozhikode');
    expect(decoded.first.includeReturn, isTrue);
    expect(decoded.last.city, CampCity.thrissur);
  });

  test('invalid shared custom visit is rejected instead of silently dropped', () {
    expect(
      () => decodeWorkspaceVisits([
        {'doctor': 'Anand', 'date': '2026-12-13', 'city': 'custom', 'customPlace': 'CLT'},
      ]),
      throwsFormatException,
    );
  });
}
