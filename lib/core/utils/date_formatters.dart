const List<String> _shortMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String formatShortDate(DateTime date) {
  final local = date.toLocal();
  return '${_twoDigits(local.day)} ${_shortMonths[local.month - 1]} '
      '${local.year}';
}

String formatHumanDate(DateTime date, {bool utc = false}) {
  final resolved = utc ? date.toUtc() : date.toLocal();
  return '${_shortMonths[resolved.month - 1]} ${resolved.day}, ${resolved.year}';
}

String formatHumanUtcDate(DateTime date) => formatHumanDate(date, utc: true);

String formatMonthYear(DateTime date) {
  final local = date.toLocal();
  return '${_shortMonths[local.month - 1]} ${local.year}';
}

String formatShortMonthYear(DateTime date) {
  final local = date.toLocal();
  final yr = _twoDigits(local.year % 100);
  return '${_shortMonths[local.month - 1]} $yr';
}

String formatShortDayMonth(DateTime date, {bool utc = false}) {
  final resolved = utc ? date.toUtc() : date.toLocal();
  return '${resolved.day} ${_shortMonths[resolved.month - 1]}';
}

String formatIsoDate(DateTime date, {bool utc = false}) {
  final resolved = utc ? date.toUtc() : date.toLocal();
  return '${resolved.year}-${_twoDigits(resolved.month)}-'
      '${_twoDigits(resolved.day)}';
}

String formatTimestamp(DateTime date) {
  final local = date.toLocal();
  return '${local.year}-${_twoDigits(local.month)}-${_twoDigits(local.day)} '
      '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}
