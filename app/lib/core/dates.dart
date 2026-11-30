const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

const _fullMonths = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// "12 nov 2026, 8:27 p. m." in the phone's local time, as in the design.
String formatDateTime(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}, '
      '${formatTime(local)}';
}

/// "8:27 p. m." in the phone's local time.
String formatTime(DateTime value) {
  final local = value.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minutes = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'a. m.' : 'p. m.';
  return '$hour12:$minutes $period';
}

/// "Hoy, 8:27 p. m.", "Ayer, 9:03 a. m." or [formatDateTime] for older days.
/// [now] is only passed by tests.
String formatRecentDateTime(DateTime value, {DateTime? now}) {
  return switch (_daysAgo(value, now ?? DateTime.now())) {
    0 => 'Hoy, ${formatTime(value)}',
    1 => 'Ayer, ${formatTime(value)}',
    _ => formatDateTime(value),
  };
}

/// The header of a day in the history: "Hoy", "Ayer", "10 de noviembre",
/// or "10 de noviembre de 2025" for another year. [now] is only passed by tests.
String formatDayLabel(DateTime value, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final local = value.toLocal();
  return switch (_daysAgo(local, today)) {
    0 => 'Hoy',
    1 => 'Ayer',
    _ when local.year == today.year =>
      '${local.day} de ${_fullMonths[local.month - 1]}',
    _ => '${local.day} de ${_fullMonths[local.month - 1]} de ${local.year}',
  };
}

/// The local calendar day of [value], at midnight. Two moments on the same day
/// give equal results, so it is used to group movements by day.
DateTime localDay(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// How many calendar days before [now] the day of [value] is (0 = today).
/// Compares days, not 24-hour blocks: 11:59 p. m. yesterday is 1 even if it
/// was one minute ago.
int _daysAgo(DateTime value, DateTime now) {
  final day = localDay(value);
  final today = localDay(now);
  // In UTC every day has exactly 24 hours, so a daylight saving change in
  // between does not turn one day into 0.96 days.
  final a = DateTime.utc(day.year, day.month, day.day);
  final b = DateTime.utc(today.year, today.month, today.day);
  return b.difference(a).inDays;
}
