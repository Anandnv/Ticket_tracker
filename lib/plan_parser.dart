import 'models.dart';
import 'travel_resolution.dart';

class PlanParseResult {
  const PlanParseResult({
    required this.visits,
    required this.warnings,
    required this.monthLabel,
    this.doctors = const [],
    this.locationAliases = const [],
    this.doctorAliases = const [],
  });

  final List<CampVisit> visits;
  final List<String> warnings;
  final String? monthLabel;
  final List<DoctorRecord> doctors;
  final List<LocationAlias> locationAliases;
  final List<DoctorAlias> doctorAliases;
}

/// One doctor visit discovered in the source. Missing information stays null
/// until the user supplies it; no year or location is silently guessed.
class PlanImportEntry {
  const PlanImportEntry({
    required this.doctor,
    required this.day,
    required this.month,
    required this.year,
    required this.city,
    this.doctorId,
    this.doctorNeedsReview = false,
    this.originalLocation,
    this.locationResolution,
    this.dateNeedsReview = false,
    this.sourceWeekday,
  });

  final String doctor;
  final int day;
  final int? month;
  final int? year;
  final CampCity? city;
  final String? doctorId;
  final bool doctorNeedsReview;
  final String? originalLocation;
  final LocationResolution? locationResolution;
  final bool dateNeedsReview;
  final String? sourceWeekday;
}

/// An explicit route for an imported visit outside the automatic camp cities.
class ManualImportRoute {
  const ManualImportRoute({
    required this.from,
    required this.to,
    required this.includeReturn,
  });

  final String from;
  final String to;
  final bool includeReturn;
}

class PlanImportDraft {
  const PlanImportDraft({required this.entries, required this.warnings});

  final List<PlanImportEntry> entries;
  final List<String> warnings;

  bool get needsYear => entries.any((entry) => entry.year == null);
  bool get needsMonth => entries.any((entry) => entry.month == null);
  bool get needsLocations => entries.any((entry) => entry.city == null && (entry.locationResolution == null || entry.locationResolution!.requiresReview));
  bool get needsDoctors => entries.any((entry) => entry.doctorNeedsReview && entry.doctorId == null);
  bool get needsDateReview => entries.any((entry) => entry.dateNeedsReview);
  bool get needsDetails => needsYear || needsMonth || needsLocations || needsDoctors || needsDateReview;

  /// Builds a review only after all missing fields have been explicitly filled.
  PlanParseResult resolve({
    int? defaultYear,
    int? defaultMonth,
    Map<int, CampCity> locations = const {},
    Map<int, ManualImportRoute> customRoutes = const {},
    Map<int, DoctorRecord> doctors = const {},
    Map<int, LocationResolution> resolvedLocations = const {},
    Map<int, DateTime> confirmedDates = const {},
    List<LocationAlias> locationAliases = const [],
    List<DoctorAlias> doctorAliases = const [],
  }) {
    final visits = <CampVisit>[];
    final resultWarnings = [...warnings];
    final seen = <CampVisit>{};
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final dateChoice = confirmedDates[i];
      final year = dateChoice?.year ?? entry.year ?? defaultYear;
      final month = dateChoice?.month ?? entry.month ?? defaultMonth;
      final city = entry.city ?? locations[i];
      final customRoute = entry.city == null ? customRoutes[i] : null;
      final selectedDoctor = doctors[i];
      final doctorId = selectedDoctor?.id ?? entry.doctorId;
      final doctorName = selectedDoctor?.name ?? entry.doctor;
      if (entry.doctorNeedsReview && doctorId == null) {
        throw FormatException('Choose or confirm a doctor for ${doctorDisplay(entry.doctor)}.');
      }
      if (entry.dateNeedsReview && dateChoice == null) {
        throw FormatException('Confirm the imported date for ${doctorDisplay(entry.doctor)}.');
      }
      if (year == null || year < 2000 || year > 2099) {
        throw const FormatException('Choose a year between 2000 and 2099 for dates missing a year.');
      }
      if (month == null || month < 1 || month > 12) {
        throw const FormatException('Choose a month for dates missing a month.');
      }
      final day = dateChoice?.day ?? entry.day;
      final date = DateTime(year, month, day);
      if (date.year != year || date.month != month || date.day != day) {
        throw FormatException('Invalid visit date for ${doctorDisplay(entry.doctor)}: $day/$month/$year.');
      }
      if (entry.sourceWeekday != null) {
        final actual = const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][date.weekday - 1];
        if (entry.sourceWeekday!.toLowerCase() != actual.toLowerCase()) resultWarnings.add('Weekday mismatch for ${doctorDisplay(entry.doctor)} on ${dateKey(date)}: ${entry.sourceWeekday} was supplied; $actual is correct. The date was retained.');
      }
      late final CampVisit visit;
      final resolution = resolvedLocations[i] ?? entry.locationResolution;
      if (customRoute != null) {
        final from = normalizeLocation(customRoute.from);
        final to = normalizeLocation(customRoute.to);
        if (from.isEmpty || to.isEmpty || from.toUpperCase() == to.toUpperCase()) {
          throw FormatException('Enter different From and To locations for ${doctorDisplay(entry.doctor)} on day ${entry.day}.');
        }
        visit = CampVisit(
          doctor: doctorName, doctorId: doctorId, date: date, city: CampCity.custom,
          travelFrom: from, customPlace: to, includeReturn: customRoute.includeReturn,
          originalLocation: entry.originalLocation,
        );
      } else if (resolution != null && (resolution.status != CampaignLocationStatus.unknown || !resolution.requiresReview)) {
        if (resolution.stationCode == 'TCR' || resolution.stationCode == 'TVC') {
          visit = CampVisit(doctor: doctorName, doctorId: doctorId, date: date,
              city: resolution.stationCode == 'TCR' ? CampCity.thrissur : CampCity.trivandrum,
              originalLocation: entry.originalLocation ?? resolution.original);
        } else {
          visit = CampVisit(doctor: doctorName, doctorId: doctorId, date: date, city: CampCity.custom,
              customPlace: resolution.location, travelFrom: 'TIR', includeReturn: !resolution.excluded,
              originalLocation: entry.originalLocation ?? resolution.original, stationCode: resolution.stationCode,
              locationStatus: resolution.status, locationConfirmed: resolution.source == 'confirmed' || resolution.status == CampaignLocationStatus.outside || resolution.excluded);
        }
      } else {
        if (city == null || city == CampCity.custom) {
          throw FormatException('Choose a location for ${doctorDisplay(entry.doctor)} on day ${entry.day}.');
        }
        visit = CampVisit(doctor: doctorName, doctorId: doctorId, date: date, city: city,
            originalLocation: entry.originalLocation);
      }
      if (!seen.add(visit)) {
        resultWarnings.add('Duplicate skipped: ${doctorDisplay(entry.doctor)} on ${visit.dateKey} (${visit.placeLabel}).');
        continue;
      }
      visits.add(visit);
    }

    if (visits.isEmpty) throw const FormatException('No visits found to import.');
    visits.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final byCity = a.placeLabel.compareTo(b.placeLabel);
      if (byCity != 0) return byCity;
      return a.doctor.compareTo(b.doctor);
    });

    final byDoctorDay = <String, List<CampVisit>>{};
    for (final visit in visits) {
      byDoctorDay.putIfAbsent('${visit.doctorId ?? visit.doctor}|${visit.dateKey}', () => []).add(visit);
    }
    for (final group in byDoctorDay.values) {
      final cities = group.map((v) => v.placeLabel).toSet();
      if (cities.length > 1) {
        final first = group.first;
        resultWarnings.add('Conflict: ${doctorDisplay(first.doctor)} is listed in multiple cities on ${first.dateKey} (${cities.join(' and ')}). Please verify.');
      }
    }

    final months = visits.map((v) => '${v.date.year}-${v.date.month}').toSet();
    final first = visits.first.date;
    final monthLabel = months.length == 1 ? '${_monthNames[first.month - 1]} ${first.year}' : null;
    return PlanParseResult(visits: visits, warnings: resultWarnings, monthLabel: monthLabel,
        doctors: doctors.values.toList(), locationAliases: locationAliases, doctorAliases: doctorAliases);
  }
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

int? _monthNumber(String value) {
  final lower = value.toLowerCase();
  if (lower.length < 3) return null;
  final short = lower.substring(0, 3);
  for (var i = 0; i < _monthNames.length; i++) {
    if (_monthNames[i].toLowerCase().startsWith(short)) return i + 1;
  }
  return null;
}

final _monthWord = RegExp(
  r'\b(?:january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b',
  caseSensitive: false,
);
final _yearWord = RegExp(r'\b20\d{2}\b');
final _doctorPattern = RegExp(
  "\\b(?:$doctorTitlePrefixPattern)+"
  r"((?:[A-Za-z]\.\s+)+(?:[A-Za-z][A-Za-z'’\-]*)?|[A-Za-z][A-Za-z'’\-]*)",
  caseSensitive: false,
);
final _visitPrefix = RegExp(r'^\s*visit\s*#?\s*\d+\s*:\s*', caseSensitive: false);
final _visitMarker = RegExp(r'^\s*visit\b', caseSensitive: false);
final _monthFirst = RegExp(
  r'\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\s+(\d{1,2})(?:st|nd|rd|th)?\b',
  caseSensitive: false,
);
final _dayFirst = RegExp(
  r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b',
  caseSensitive: false,
);
final _isoDate = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b');
final _numericDate = RegExp(r'\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}|\d{2}))?(?![\d/\-])');
final _dayOnly = RegExp(
  r'^\s*(\d{1,2})(?:st|nd|rd|th)?(?:\s*\([^)]*\))?(?:\s*[-–—:.,](?!\s*\d)\s*|\s+(?=[A-Za-z]))',
  caseSensitive: false,
);
final _weekday = RegExp(r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b', caseSensitive: false);

/// Reads a leading day from a visit row, with or without punctuation before
/// the doctor/location. Shared with AI date evidence; does not match numeric dates.
int? dayOnlyFromPlanRow(String row) {
  final prefix = _visitPrefix.firstMatch(row);
  final content = prefix == null ? row : row.substring(prefix.end);
  final match = _dayOnly.firstMatch(content);
  return match == null ? null : int.parse(match.group(1)!);
}

final _nameContinuation = RegExp(r'^\s+([A-Z][a-z]+(?:[-’\x27][A-Za-z]+)*)');
final _nonNameWords = RegExp(r'^(?:dr|and|at|on|visit|visits|camp|schedule|hospital|clinic|centre|center|medical|place|hall|station|college|office|school|venue|road|junction|for|to|from|in|the|tba|tbd|kochi|cochin|dubai|trivandrum|thrissur|trissur|tvm|tvc|tcr|tir|monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|march|april|may|june|july|august|september|october|november|december)$', caseSensitive: false);

(String, int) _expandedDoctor(String text, RegExpMatch match) {
  var name = match.group(1)!;
  var end = match.end;
  for (var i = 0; i < 3; i++) {
    final tail = text.substring(end);
    final continuation = _nameContinuation.firstMatch(tail);
    if (continuation == null) break;
    final token = continuation.group(1)!;
    final resolved = const LocationResolver().resolve(token);
    if (_nonNameWords.hasMatch(token) || resolved.stationCode != null || resolved.candidates.isNotEmpty || resolved.status == CampaignLocationStatus.outside || resolved.excluded) break;
    if (RegExp(r'^\s+(?:Hospital|Clinic|Centre|Center|Place|Hall|Station|College|Office|School|Venue|Road|Junction)\b', caseSensitive: false).hasMatch(tail.substring(continuation.end))) break;
    name = '$name $token';
    end += continuation.end;
  }
  return (name, end);
}

String _withoutDoctors(String text) {
  final matches = _doctorPattern.allMatches(text).toList();
  for (final match in matches.reversed) {
    final end = _expandedDoctor(text, match).$2;
    text = text.replaceRange(match.start, end, '');
  }
  return text;
}

Set<CampCity> _citiesIn(String line) {
  final cities = <CampCity>{};
  if (RegExp(r'\b(?:thrissur|trissur|tcr)\b', caseSensitive: false).hasMatch(line)) {
    cities.add(CampCity.thrissur);
  }
  if (RegExp(r'\b(?:tvm|tvc|trivandrum|thiruvananthapuram)\b', caseSensitive: false).hasMatch(line)) {
    cities.add(CampCity.trivandrum);
  }
  return cities;
}

/// Extracts visit rows from the text. Month/year headings and city labels are
/// optional: details missing or ambiguous after extraction are resolved by the
/// user before a plan can be reviewed or applied.
PlanImportDraft analyzeTourPlan(String text) {
  final years = _yearWord.allMatches(text).map((m) => int.parse(m.group(0)!)).toSet();
  for (final match in _numericDate.allMatches(text)) {
    final rawYear = match.group(3);
    if (rawYear != null) {
      final year = int.parse(rawYear);
      years.add(rawYear.length == 2 ? 2000 + year : year);
    }
  }
  final months = _monthWord.allMatches(text).map((m) => _monthNumber(m.group(0)!)).whereType<int>().toSet();
  final globalYear = years.length == 1 ? years.single : null;
  final globalMonth = months.length == 1 ? months.single : null;
  final entries = <PlanImportEntry>[];
  final warnings = <String>[];
  final numberedVisit = RegExp(r'^\s*visit\s*#?\s*\d+', caseSensitive: false);
  CampCity? currentCity;
  String? currentUnknownLocation;

  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final doctors = _doctorPattern.allMatches(line).toList();
    final cities = _citiesIn(line);
    final prefix = _visitPrefix.firstMatch(line);
    final isVisitLine = _visitMarker.hasMatch(line);
    if (doctors.isEmpty && !isVisitLine) {
      if (cities.length == 1) {
        currentCity = cities.single;
        currentUnknownLocation = null;
        continue;
      }
      // Do not carry a previous city into an unknown or ambiguous section.
      final unknownLabel = cities.isEmpty &&
          !_monthWord.hasMatch(line) &&
          !_yearWord.hasMatch(line) &&
          RegExp(r'^[A-Za-z][A-Za-z .()/&\-]{0,79}:?\s*$').hasMatch(line);
      if (cities.length > 1 || unknownLabel) {
        currentCity = null;
        currentUnknownLocation = unknownLabel && !line.toLowerCase().contains('visit')
            ? normalizeLocation(line.replaceAll(RegExp(r':\s*$'), '')) : null;
      }
    }

    // Skip the visit number itself before looking for dates.
    final content = prefix == null ? line : line.substring(prefix.end);
    final iso = _isoDate.firstMatch(content);
    final monthFirst = _monthFirst.firstMatch(content);
    final dayFirst = _dayFirst.firstMatch(content);
    final numeric = _numericDate.firstMatch(content);
    final dayOnly = _dayOnly.firstMatch(content);
    int? day;
    int? month;
    int? dateStart;
    int? dateEnd;
    int? explicitYear;
    if (iso != null) {
      dateStart = iso.start;
      dateEnd = iso.end;
      explicitYear = int.parse(iso.group(1)!);
      month = int.parse(iso.group(2)!);
      day = int.parse(iso.group(3)!);
    } else if (monthFirst != null) {
      dateStart = monthFirst.start;
      dateEnd = monthFirst.end;
      month = _monthNumber(monthFirst.group(1)!);
      day = int.parse(monthFirst.group(2)!);
    } else if (dayFirst != null) {
      dateStart = dayFirst.start;
      dateEnd = dayFirst.end;
      day = int.parse(dayFirst.group(1)!);
      month = _monthNumber(dayFirst.group(2)!);
    } else if (numeric != null) {
      dateStart = numeric.start;
      dateEnd = numeric.end;
      day = int.parse(numeric.group(1)!);
      month = int.parse(numeric.group(2)!);
      final numericYear = numeric.group(3);
      if (numericYear != null) {
        final parsedYear = int.parse(numericYear);
        explicitYear = numericYear.length == 2 ? 2000 + parsedYear : parsedYear;
      }
    } else if (dayOnly != null) {
      dateStart = dayOnly.start;
      dateEnd = dayOnly.end;
      day = int.parse(dayOnly.group(1)!);
    }

    if (day == null || doctors.isEmpty) {
      final likelyUnparsedRow = doctors.isNotEmpty &&
          !_monthWord.hasMatch(line) && !_yearWord.hasMatch(line);
      if (numberedVisit.hasMatch(line) || (day != null && doctors.isEmpty) || likelyUnparsedRow) {
        warnings.add(doctors.isEmpty ? 'No doctor name found in: "$line"' : 'Could not parse: "$line"');
      }
      continue;
    }
    if (month != null && (month < 1 || month > 12)) {
      throw FormatException('Invalid month in: "$line"');
    }
    final rowYears = _yearWord.allMatches(content).map((m) => int.parse(m.group(0)!)).toSet();
    final year = explicitYear ?? (rowYears.length == 1 ? rowYears.single : globalYear);
    // Do not reuse a previous city when a row appears to name an
    // unrecognised place around the date; ask the user instead.
    final contentDoctors = _doctorPattern.allMatches(content).toList();
    final doctorInContent = contentDoctors.isEmpty ? null : contentDoctors.first;
    final unknownPrefixText = _withoutDoctors(content.substring(0, dateStart ?? 0))
        .replaceAll(_weekday, '')
        .replaceAll(RegExp(r'\b(?:and|at|on|visit|camp|schedule)\b', caseSensitive: false), '');
    final unknownPrefix = cities.isEmpty && RegExp(r'[A-Za-z]').hasMatch(unknownPrefixText);
    var betweenDateAndDoctor = '';
    if (dateEnd != null && doctorInContent != null && doctorInContent.start >= dateEnd) {
      betweenDateAndDoctor = content.substring(dateEnd, doctorInContent.start)
          .replaceAll(_yearWord, '')
          .replaceAll(RegExp(r'\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b', caseSensitive: false), '');
    }
    final trailing = contentDoctors.isEmpty ? '' : content.substring(_expandedDoctor(content, contentDoctors.last).$2)
        .replaceAll(RegExp(r'\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|and|at|on|camp|visit)\b', caseSensitive: false), '')
        .replaceAll(_yearWord, '');
    final unknownSuffix = cities.isEmpty && (RegExp(r'[A-Za-z]').hasMatch(betweenDateAndDoctor) || RegExp(r'[A-Za-z]').hasMatch(trailing));
    String? inlineLocation;
    if (unknownPrefix) {
      inlineLocation = normalizeLocation(unknownPrefixText.replaceAll(RegExp(r'^[\s,:;–-]+|[\s,:;–-]+$'), ''));
    } else if (unknownSuffix) {
      inlineLocation = normalizeLocation((RegExp(r'[A-Za-z]').hasMatch(betweenDateAndDoctor) ? betweenDateAndDoctor : trailing).replaceAll(RegExp(r'^[\s,:;–-]+|[\s,:;–-]+$'), ''));
    }
    if (unknownPrefix || unknownSuffix) {
      currentCity = null;
      currentUnknownLocation = null;
    }
    final city = cities.length == 1 ? cities.single : (cities.isEmpty ? currentCity : null);
    final originalLocation = cities.isNotEmpty ? null : (inlineLocation ?? currentUnknownLocation);
    for (final match in doctors) {
      final doctor = normalizeDoctorName(_expandedDoctor(line, match).$1);
      if (doctor.isEmpty) continue;
      entries.add(PlanImportEntry(
        doctor: doctor,
        day: day,
        month: month ?? globalMonth,
        year: year,
        city: city,
        originalLocation: originalLocation,
        sourceWeekday: _weekday.firstMatch(content)?.group(1),
      ));
    }
  }
  if (entries.isEmpty) {
    throw const FormatException('No visits found. Include a date and doctor name for each visit.');
  }
  return PlanImportDraft(entries: entries, warnings: warnings);
}

/// Parses plans with enough information to resolve each visit. Callers with
/// missing details can use [analyzeTourPlan] and supply them to [PlanImportDraft.resolve].
PlanParseResult parseTourPlanDetailed(String text) => analyzeTourPlan(text).resolve();

List<CampVisit> parseTourPlan(String text) => parseTourPlanDetailed(text).visits;
