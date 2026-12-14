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

/// The interpretation of a campaign location. Null is a legacy/manual route.
enum CampaignLocationStatus { verified, outside, unknown, excluded }

/// A single doctor visit. Custom visits have an explicit, independent route.
class CampVisit {
  const CampVisit({
    required this.doctor,
    required this.date,
    required this.city,
    this.customPlace,
    this.travelFrom,
    this.includeReturn = false,
    this.doctorId,
    this.originalLocation,
    this.stationCode,
    this.locationStatus,
    this.locationConfirmed = false,
  });

  final String doctor;
  final DateTime date;
  final CampCity city;
  final String? customPlace;
  final String? travelFrom;
  final bool includeReturn;
  final String? doctorId;
  final String? originalLocation;
  final String? stationCode;
  final CampaignLocationStatus? locationStatus;
  final bool locationConfirmed;

  bool get isManualRoute => city == CampCity.custom;
  bool get isCampaignRoute => isManualRoute && locationStatus != null;
  String get placeLabel => isManualRoute ? normalizeLocation(customPlace ?? '') : city.label;
  String get stationLabel => isManualRoute ? (stationCode ?? placeLabel) : city.station;
  String get dateKey => _dateKey(date);

  Map<String, dynamic> toJson() => {
        'doctor': doctor,
        'date': date.toIso8601String(),
        'city': city.name,
        if (isManualRoute) 'customPlace': customPlace,
        if (isManualRoute) 'travelFrom': travelFrom,
        if (isManualRoute) 'includeReturn': includeReturn,
        if (doctorId != null) 'doctorId': doctorId,
        if (originalLocation != null) 'originalLocation': originalLocation,
        if (stationCode != null) 'stationCode': stationCode,
        if (locationStatus != null) 'locationStatus': locationStatus!.name,
        if (locationConfirmed) 'locationConfirmed': true,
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
    final statusName = json['locationStatus'];
    final status = statusName == null ? null : CampaignLocationStatus.values
        .where((value) => value.name == statusName).firstOrNull;
    if (statusName != null && status == null) {
      throw FormatException('Unknown campaign location status: $statusName');
    }
    final doctorId = json['doctorId'];
    if (doctorId != null && (doctorId is! String || doctorId.trim().isEmpty)) {
      throw const FormatException('Invalid doctor ID.');
    }
    final code = json['stationCode'];
    if (code != null && (code is! String || !RegExp(r'^[A-Za-z]{1,6}$').hasMatch(code))) {
      throw const FormatException('Invalid station code format.');
    }
    return CampVisit(
      doctor: normalizeDoctorName(json['doctor'] as String? ?? ''),
      date: dateOnly(DateTime.parse(json['date'] as String)),
      city: city,
      customPlace: city == CampCity.custom ? place : null,
      travelFrom: city == CampCity.custom ? from : null,
      includeReturn: city == CampCity.custom && json['includeReturn'] == true,
      doctorId: doctorId as String?,
      originalLocation: json['originalLocation'] as String?,
      stationCode: code == null ? null : (code as String).toUpperCase(),
      locationStatus: status,
      locationConfirmed: json['locationConfirmed'] == true,
    );
  }

  CampVisit copyWith({DateTime? date, String? doctor, CampCity? city}) => CampVisit(
        doctor: doctor ?? this.doctor,
        date: date ?? this.date,
        city: city ?? this.city,
        customPlace: customPlace,
        travelFrom: travelFrom,
        includeReturn: includeReturn,
        doctorId: doctorId,
        originalLocation: originalLocation,
        stationCode: stationCode,
        locationStatus: locationStatus,
        locationConfirmed: locationConfirmed,
      );

  String get identityDoctor => doctorId ?? doctor;
  String get locationIdentity => !isManualRoute ? city.station :
      (isCampaignRoute && stationCode != null ? stationCode! : placeLabel.toUpperCase());

  /// Identity excludes the optional return setting so it can be edited.
  bool sameVisit(CampVisit other) {
    if (dateKey != other.dateKey) return false;
    if (doctorId != null || other.doctorId != null) {
      if ((doctorId ?? visitDoctorIdentity(doctor)) != (other.doctorId ?? visitDoctorIdentity(other.doctor))) return false;
    } else if (normalizeDoctorName(doctor) != normalizeDoctorName(other.doctor)) {
      return false;
    }
    if (isManualRoute != other.isManualRoute) return false;
    if (isManualRoute && isCampaignRoute != other.isCampaignRoute) return false;
    if (isManualRoute && isCampaignRoute) {
      if (originalLocation != null && other.originalLocation != null && normalizeLocation(originalLocation!).toLowerCase() == normalizeLocation(other.originalLocation!).toLowerCase()) {
        return stationCode == null || other.stationCode == null || stationCode!.toUpperCase() == other.stationCode!.toUpperCase();
      }
      return locationIdentity == other.locationIdentity;
    }
    if (isManualRoute) {
      return locationIdentity == other.locationIdentity &&
          normalizeLocation(travelFrom ?? '').toUpperCase() == normalizeLocation(other.travelFrom ?? '').toUpperCase();
    }
    return city == other.city;
  }

  @override
  bool operator ==(Object other) => other is CampVisit && sameVisit(other);

  @override
  // Location may be represented by a legacy city, a confirmed code, or an
  // unresolved spelling; equal visits can cross those representations.
  int get hashCode => Object.hash(doctorId ?? visitDoctorIdentity(doctor), dateKey);

  @override
  String toString() => 'CampVisit($doctor, $dateKey, $placeLabel)';
}

/// Normalizes spacing without assuming a particular station or city spelling.
String normalizeLocation(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');

// Kept here so visit equality and the resolver share the same legacy ID rule
// without making domain models depend on the travel resolver.
String visitDoctorIdentity(String raw) {
  final name = normalizeDoctorName(raw);
  final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isNotEmpty) return 'doctor:$slug';
  return 'doctor:x${name.codeUnits.map((v) => v.toRadixString(16)).join()}';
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

/// Shared by import and normalization; punctuation or whitespace must separate
/// the title from a name so words like "Drew" are not mistaken for "Dr".
const doctorTitlePrefixPattern = r'Dr(?=[\s.\-–—]|$)[\s.\-–—]*';

/// Normalizes a doctor name for identity/comparison.
/// Strips a leading doctor title, collapses whitespace, and title-cases.
String normalizeDoctorName(String raw) {
  var name = raw
      .trim()
      .replaceFirst(RegExp('^(?:$doctorTitlePrefixPattern)+', caseSensitive: false), '')
      .trim();
  // Strip trailing possessive "'s" (e.g. "Suhail's" from headings/copied text).
  name = name.replaceFirst(RegExp(r"['’]s$", caseSensitive: false), '');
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

/// Validates calendar components before allowing legacy ISO timestamps.
DateTime? parseCalendarDate(String raw) {
  final value = raw.trim();
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|T)').firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  if (value.length == 10) return date;
  return DateTime.tryParse(value) == null ? null : date;
}

/// Formats a doctor name for display.
String doctorDisplay(String normalizedName) => 'Dr. $normalizedName';
