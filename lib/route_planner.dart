import 'models.dart';

/// Builds the rail-ticket legs for a set of camp visits.
///
/// Rules (per doctor, visits sorted chronologically):
/// 1. Begin a trip at Tirur (TIR).
/// 2. Add a rail leg when the next camp is at a different station.
/// 3. Consecutive calendar-day camps (difference <= 1 day) are linked in one
///    trip, in date order.
/// 4. After the last camp in a trip, add a return leg to TIR.
/// 5. If the next camp is more than one calendar day later, close the previous
///    trip with a return to TIR and start the later trip from TIR.
/// 6. Same-station consecutive visits do not generate an inter-camp ticket, but
///    the stay is still considered part of the same trip.
/// Manual visits instead create their specified route and optional return,
/// independently of the automatic itinerary.
List<TicketLeg> buildTicketLegs(List<CampVisit> visits) {
  final byDoctor = <String, List<CampVisit>>{};
  final manualLegs = <TicketLeg>[];
  for (final visit in visits) {
    final doctor = normalizeDoctorName(visit.doctor);
    if (doctor.isEmpty) continue;
    final normalized = visit.copyWith(doctor: doctor, date: dateOnly(visit.date));
    if (normalized.isManualRoute) {
      final from = normalizeLocation(normalized.travelFrom ?? '');
      final to = normalizeLocation(normalized.placeLabel);
      if (from.isEmpty || to.isEmpty || from.toUpperCase() == to.toUpperCase()) continue;
      String manualId(String direction) =>
          '$doctor|manual:${Uri.encodeComponent(from.toUpperCase())}>'
          '${Uri.encodeComponent(to.toUpperCase())}:$direction|${dateKey(normalized.date)}';
      manualLegs.add(TicketLeg(
        id: manualId('out'),
        doctor: doctor,
        from: from,
        to: to,
        suggestedDate: normalized.date,
        campCity: CampCity.custom,
        campDate: normalized.date,
        customCampPlace: to,
        kind: 'To visit',
      ));
      if (normalized.includeReturn) {
        manualLegs.add(TicketLeg(
          id: manualId('back'),
          doctor: doctor,
          from: to,
          to: from,
          suggestedDate: normalized.date,
          campCity: CampCity.custom,
          campDate: normalized.date,
          customCampPlace: to,
          kind: 'Return trip',
        ));
      }
    } else {
      byDoctor.putIfAbsent(doctor, () => []).add(normalized);
    }
  }

  final result = <TicketLeg>[...manualLegs];
  for (final entry in byDoctor.entries) {
    final ordered = [...entry.value]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        if (byDate != 0) return byDate;
        // Deterministic tie-break for same-day entries (unusual data).
        return a.city.label.compareTo(b.city.label);
      });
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
          // of the preceding camp. The staff can edit this before booking.
          final suggested = (current == 'TIR' || previous == null)
              ? visit.date
              : previous.date;
          result.add(TicketLeg(
            id: legId(entry.key, current, destination, visit.date),
            doctor: entry.key,
            from: current,
            to: destination,
            suggestedDate: dateOnly(suggested),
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
          id: legId(entry.key, current, 'TIR', previous.date),
          doctor: entry.key,
          from: current,
          to: 'TIR',
          suggestedDate: dateOnly(previous.date),
          campCity: previous.city,
          campDate: previous.date,
          kind: 'Return to Tirur',
        ));
      }
      trip = [];
    }

    for (final visit in ordered) {
      if (trip.isNotEmpty) {
        final days = dateOnly(visit.date)
            .difference(dateOnly(trip.last.date))
            .inDays;
        if (days > 1) finishTrip();
      }
      trip.add(visit);
    }
    finishTrip();
  }

  // Sort across doctors by date, but preserve generation order within the same
  // doctor+date so trip legs read naturally (e.g. TIR->TCR before TCR->TVC).
  final indexed = result.asMap().entries.toList();
  indexed.sort((a, b) {
    final byDate = a.value.suggestedDate.compareTo(b.value.suggestedDate);
    if (byDate != 0) return byDate;
    final byDoctor = a.value.doctor.compareTo(b.value.doctor);
    if (byDoctor != 0) return byDoctor;
    return a.key.compareTo(b.key);
  });
  return indexed.map((e) => e.value).toList();
}

/// Stable leg identity. Booked/override state is keyed by this.
String legId(String doctor, String from, String to, DateTime campDate) {
  final name = normalizeDoctorName(doctor);
  return '$name|$from-$to|${dateKey(campDate)}';
}
