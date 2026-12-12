enum CampCity { thrissur, trivandrum, custom }

extension CampCityLabel on CampCity {
  String get label => switch (this) {
        CampCity.thrissur => 'Thrissur',
        CampCity.trivandrum => 'Trivandrum',
        CampCity.custom => 'Custom',
      };
  String get station => switch (this) {
        CampCity.thrissur => 'TCR',
        CampCity.trivandrum => 'TVC',
        CampCity.custom => '',
      };
}

/// A single doctor visit. Custom visits have an explicit, independent route.
class CampVisit {
  const CampVisit({
    required this.doctor,
    required this.date,
    required this.city,
    this.customPlace,
    this.travelFrom,
    this.includeReturn = false,
  });

  final String doctor;
  final DateTime date;
  final CampCity city;
  final String? customPlace;
  final String? travelFrom;
  final bool includeReturn;

  bool get isManualRoute => city == CampCity.custom;
  String get placeLabel => isManualRoute ? (customPlace ?? '') : city.label;
  String get stationLabel => isManualRoute ? placeLabel : city.station;
  String get dateKey => _dateKey(date);

  Map<String, dynamic> toJson() => {
        'doctor': doctor,
        'date': date.toIso8601String(),
        'city': city.name,
        if (isManualRoute) 'customPlace': customPlace,
        if (isManualRoute) 'travelFrom': travelFrom,
        if (isManualRoute) 'includeReturn': includeReturn,
      };

  factory CampVisit.fromJson(Map<String, dynamic> json) {
    final cityName = json['city'] as String? ?? '';
    CampCity? city;
    for (final candidate in CampCity.values) {
      if (candidate.name == cityName) {
        city = candidate;
        break;
      }
    }
    if (city == null) throw FormatException('Unknown visit location: $cityName');
    final place = normalizeLocation((json['customPlace'] ?? '').toString());
    final from = normalizeLocation((json['travelFrom'] ?? '').toString());
    if (city == CampCity.custom &&
        (place.isEmpty || from.isEmpty || place.toUpperCase() == from.toUpperCase())) {
      throw const FormatException('A manual visit needs different From and To locations.');
    }
    if (city == CampCity.custom && json['includeReturn'] is! bool) {
      throw const FormatException('A manual visit needs a valid return-ticket choice.');
    }
    return CampVisit(
      doctor: normalizeDoctorName(json['doctor'] as String? ?? ''),
      date: dateOnly(DateTime.parse(json['date'] as String)),
      city: city,
      customPlace: city == CampCity.custom ? place : null,
      travelFrom: city == CampCity.custom ? from : null,
      includeReturn: city == CampCity.custom && json['includeReturn'] == true,
    );
  }

  CampVisit copyWith({DateTime? date, String? doctor, CampCity? city}) => CampVisit(
        doctor: doctor ?? this.doctor,
        date: date ?? this.date,
        city: city ?? this.city,
        customPlace: customPlace,
        travelFrom: travelFrom,
        includeReturn: includeReturn,
      );

  /// Identity of a visit excludes the optional return setting so it can be edited.
  bool sameVisit(CampVisit other) =>
      doctor == other.doctor && dateKey == other.dateKey && city == other.city &&
      (!isManualRoute ||
          (placeLabel.toUpperCase() == other.placeLabel.toUpperCase() &&
              (travelFrom ?? '').toUpperCase() == (other.travelFrom ?? '').toUpperCase()));

  @override
  bool operator ==(Object other) => other is CampVisit && sameVisit(other);

  @override
  int get hashCode => Object.hash(doctor, dateKey, city,
      isManualRoute ? placeLabel.toUpperCase() : null,
      isManualRoute ? (travelFrom ?? '').toUpperCase() : null);

  @override
  String toString() => 'CampVisit($doctor, $dateKey, $placeLabel)';
}

/// Normalizes spacing without assuming a particular station or city spelling.
String normalizeLocation(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');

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
    this.customCampPlace,
  });

  final String id;
  final String doctor;
  final String from;
  final String to;
  final DateTime suggestedDate;
  final CampCity campCity;
  final DateTime campDate;
  final String kind;
  final String? customCampPlace;
  String get campPlace => customCampPlace ?? campCity.label;
}

/// Normalizes a doctor name for identity/comparison.
/// Strips a leading "Dr"/"Dr." prefix, collapses whitespace, and title-cases.
String normalizeDoctorName(String raw) {
  var name = raw
      .trim()
      .replaceFirst(RegExp(r'^(Dr\.?\s*)+', caseSensitive: false), '')
      .trim();
  // Strip trailing possessive "'s" (e.g. "Suhail's" from headings/copied text).
  name = name.replaceFirst(RegExp(r"'s$", caseSensitive: false), '');
  name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty) return '';
  // Title-case each space-separated token; preserve internal hyphens/apostrophes.
  return name
      .split(' ')
      .map(_titleCaseToken)
      .where((w) => w.isNotEmpty)
      .join(' ');
}

String _titleCaseToken(String token) {
  if (token.isEmpty) return token;
  // Title-case segments around hyphens/apostrophes while keeping delimiters.
  final buffer = StringBuffer();
  var capitalizeNext = true;
  for (var i = 0; i < token.length; i++) {
    final ch = token[i];
    if (ch == '-' || ch == "'" || ch == '’') {
      buffer.write(ch);
      capitalizeNext = true;
    } else {
      buffer.write(capitalizeNext ? ch.toUpperCase() : ch.toLowerCase());
      capitalizeNext = false;
    }
  }
  return buffer.toString();
}

/// Returns a local date-only DateTime (midnight) for safe calendar-day math.
DateTime dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

String _dateKey(DateTime dt) {
  final d = dateOnly(dt);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String dateKey(DateTime dt) => _dateKey(dt);

/// Formats a doctor name for display.
String doctorDisplay(String normalizedName) => 'Dr. $normalizedName';
