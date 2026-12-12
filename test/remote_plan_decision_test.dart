import 'package:flutter_test/flutter_test.dart';
import 'package:karunya_camp_travel/models.dart';
import 'package:karunya_camp_travel/storage.dart';
import 'package:karunya_camp_travel/supabase_sync.dart';

void main() {
  final local = AppState(
    visits: [CampVisit(doctor: 'Asha', date: DateTime(2026, 12, 3), city: CampCity.thrissur)],
    booked: const {},
    dateOverrides: const {},
  );
  const empty = AppState.empty();

  test('missing and deliberately empty cloud rows are distinct', () {
    expect(decideRemotePlan(null, local), RemotePlanDecision.noSharedState);
    expect(decideRemotePlan(empty, local), RemotePlanDecision.confirmEmptyShared);
    expect(decideRemotePlan(empty, empty), RemotePlanDecision.applyShared);
    expect(decideRemotePlan(local, empty), RemotePlanDecision.applyShared);
  });

  test('even orphaned booking or date changes require confirmation', () {
    const booked = AppState(visits: [], booked: {'leg': true}, dateOverrides: {});
    const changed = AppState(visits: [], booked: {}, dateOverrides: {'leg': '2026-12-02'});
    expect(decideRemotePlan(empty, booked), RemotePlanDecision.confirmEmptyShared);
    expect(decideRemotePlan(empty, changed), RemotePlanDecision.confirmEmptyShared);
  });
}
