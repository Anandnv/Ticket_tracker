import 'models.dart';
import 'travel_engine.dart';

/// Builds the individual ticket legs used by the existing checklist and booking
/// state. The hybrid travel engine is the single routing source of truth; legacy
/// IDs and ordering are preserved for existing bookings and date overrides.
List<TicketLeg> buildTicketLegs(List<CampVisit> visits) =>
    const TravelEngine().generate(visits).journeys.map((journey) => journey.toTicketLeg()).toList();

/// Stable legacy leg identity. New distinct doctor IDs use their confirmed ID
/// rather than colliding with another doctor who has the same display name.
String legId(String doctor, String from, String to, DateTime campDate) =>
    travelLegId(normalizeDoctorName(doctor), from, to, campDate);
