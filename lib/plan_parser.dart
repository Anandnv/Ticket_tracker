import 'models.dart';

class PlanParseResult {
  const PlanParseResult({
    required this.visits,
    required this.warnings,
    required this.monthLabel,
  });

  final List<CampVisit> visits;
  final List<String> warnings;
  final String? monthLabel;
}

/// Parses the monthly tour-plan text format used by the ops team.
///
/// Expected shape (example):
///   Dr. TAHSIN, Dr. SUHAIL'S VISIT DECEMBER 2026
///   TVM:
///   Visit #1 : December 4 (Friday) - Dr. Suhail
///   Thrissur:
///   Visit #2: December 10 (Thursday) - Dr. Tahsin and Dr. Musafir
///
/// Returns a [PlanParseResult] with normalized, deduped visits and any warnings
/// about lines that could not be understood.
PlanParseResult parseTourPlanDetailed(String text) {
  final monthHeading = RegExp(
    r'\bvisits?\b\s*:?\s*([A-Za-z]+)\s+(20\d{2})\b',
    caseSensitive: false,
  );
  final monthMatch = monthHeading.firstMatch(text);
  if (monthMatch == null) {
    throw const FormatException(
      'Could not find a heading like “VISIT DECEMBER 2026” or “VISITS : OCTOBER 2026”.',
    );
  }

  final month = _monthNumber(monthMatch.group(1)!);
  final year = int.parse(monthMatch.group(2)!);
  final monthLabel = '${_titleCase(monthMatch.group(1)!)} $year';

  CampCity? currentCity;
  final visits = <CampVisit>[];
  final warnings = <String>[];
  final seen = <String>{};

  final visitLine = RegExp(
    r'Visit\s*#?\s*\d+\s*:\s*(?:[A-Za-z]+\s+)?(\d{1,2})(?:st|nd|rd|th)?(?:\s*\([^)]*\))?\s*[-–]\s*(.*)',
    caseSensitive: false,
  );
  // Capture doctor names after "Dr"/"Dr.". Allows hyphens/apostrophes.
  final doctorPattern = RegExp(
    "Dr\\.?\\s+([A-Za-z][A-Za-z'\u2019\\-]*)",
    caseSensitive: false,
  );
  final visitMarker = RegExp(r'^\s*visit\b', caseSensitive: false);

  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    final lower = line.toLowerCase();
    final isVisitLine = visitMarker.hasMatch(lower) && !monthHeading.hasMatch(lower);

    // City header detection (e.g. "TVM:", "Thrissur (Atreya Hospital):").
    if (!isVisitLine && !monthHeading.hasMatch(lower)) {
      final hasThrissur = lower.contains('thrissur') || lower.contains('trissur');
      final hasTvm = RegExp(r'\btvm\b').hasMatch(lower) ||
          lower.contains('trivandrum') ||
          lower.contains('thiruvananthapuram');
      // Skip lines that look like the title/heading (e.g. "... VISIT DECEMBER 2026").
      final looksLikeHeading = RegExp(r'\bvisit\b.*\b20\d{2}\b', caseSensitive: false).hasMatch(line);
      if ((hasThrissur || hasTvm) && !looksLikeHeading) {
        // Prefer Thrissur if explicitly named; otherwise TVM/Trivandrum.
        currentCity = hasThrissur ? CampCity.thrissur : CampCity.trivandrum;
        continue;
      }
    }

    final match = visitLine.firstMatch(line);
    if (match == null) {
      // Warn only for lines that look like they were meant to be visit rows.
      if (isVisitLine) {
        warnings.add('Could not parse: "$line"');
      }
      continue;
    }
    if (currentCity == null) {
      warnings.add('Visit has no city heading above it: "$line"');
      continue;
    }

    final day = int.parse(match.group(1)!);
    DateTime date;
    try {
      date = DateTime(year, month, day);
    } catch (_) {
      warnings.add('Invalid date in: "$line"');
      continue;
    }

    final doctorMatches = doctorPattern.allMatches(match.group(2)!).toList();
    if (doctorMatches.isEmpty) {
      warnings.add('No doctor name found in: "$line"');
      continue;
    }

    for (final m in doctorMatches) {
      final doctor = normalizeDoctorName(m.group(1)!);
      if (doctor.isEmpty) continue;
      final visit = CampVisit(doctor: doctor, date: dateOnly(date), city: currentCity);
      final key = '${visit.doctor}|${visit.dateKey}|${visit.city.name}';
      if (seen.contains(key)) {
        warnings.add('Duplicate skipped: ${doctorDisplay(doctor)} on ${visit.dateKey} (${currentCity.label}).');
        continue;
      }
      seen.add(key);
      visits.add(visit);
    }
  }

  if (visits.isEmpty) {
    throw const FormatException(
      'No visits found. Check that city headings and “Visit #” lines are included.',
    );
  }

  // Deterministic order for review.
  visits.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final byCity = a.city.label.compareTo(b.city.label);
    if (byCity != 0) return byCity;
    return a.doctor.compareTo(b.doctor);
  });

  // Detect same-doctor same-day different-city conflicts.
  final byDoctorDay = <String, List<CampVisit>>{};
  for (final v in visits) {
    byDoctorDay.putIfAbsent('${v.doctor}|${v.dateKey}', () => []).add(v);
  }
  for (final entry in byDoctorDay.entries) {
    final cities = entry.value.map((v) => v.city.label).toSet();
    if (cities.length > 1) {
      final doctor = entry.value.first.doctor;
      final day = entry.value.first.dateKey;
      warnings.add(
        'Conflict: ${doctorDisplay(doctor)} is listed in multiple cities on $day (${cities.join(' and ')}). Please verify.',
      );
    }
  }

  return PlanParseResult(visits: visits, warnings: warnings, monthLabel: monthLabel);
}

/// Backwards-compatible wrapper used by existing tests and simple callers.
List<CampVisit> parseTourPlan(String text) => parseTourPlanDetailed(text).visits;

int _monthNumber(String value) {
  if (value.length < 3) throw FormatException('Unknown month: $value');
  final month = value.toLowerCase().substring(0, 3);
  const months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final result = months[month];
  if (result == null) throw FormatException('Unknown month: $value');
  return result;
}

String _titleCase(String value) => value.isEmpty
    ? value
    : '${value[0].toUpperCase()}${value.substring(1).toLowerCase()}';
