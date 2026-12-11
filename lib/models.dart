enum CampCity { thrissur, trivandrum }

extension CampCityLabel on CampCity {
  String get label => this == CampCity.thrissur ? 'Thrissur' : 'Trivandrum';
  String get station => this == CampCity.thrissur ? 'TCR' : 'TVC';
}

/// A single doctor camp visit (one doctor, one city, one calendar day).
class CampVisit {
  const CampVisit({
    required this.doctor,
    required this.date,
    required this.city,
  });

  final String doctor;
  final DateTime date; // normalized to local date-only (midnight)
  final CampCity city;

  String get dateKey => _dateKey(date);

  Map<String, dynamic> toJson() => {
        'doctor': doctor,
        'date': date.toIso8601String(),
        'city': city.name,
      };

  factory CampVisit.fromJson(Map<String, dynamic> json) => CampVisit(
        doctor: normalizeDoctorName(json['doctor'] as String? ?? ''),
        date: dateOnly(DateTime.parse(json['date'] as String)),
        city: CampCity.values.firstWhere(
          (c) => c.name == json['city'],
          orElse: () => CampCity.thrissur,
        ),
      );

  CampVisit copyWith({String? doctor, DateTime? date, CampCity? city}) =>
      CampVisit(
        doctor: doctor ?? this.doctor,
        date: date ?? this.date,
        city: city ?? this.city,
      );

  @override
  bool operator ==(Object other) =>
      other is CampVisit &&
      other.doctor == doctor &&
      other.dateKey == dateKey &&
      other.city == city;

  @override
  int get hashCode => Object.hash(doctor, dateKey, city);

  @override
  String toString() => 'CampVisit($doctor, $dateKey, ${city.name})';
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
  final String kind; // 'To camp' | 'Between camps' | 'Return to Tirur'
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
