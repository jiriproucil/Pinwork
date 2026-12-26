/// A calendar date has no time zone. Reject values that Dart normalizes,
/// for example February 30.
bool isValidDay(String value) {
  if (value.length != 10) return false;
  final date = DateTime.tryParse('${value}T00:00Z');
  return date != null && date.toIso8601String().startsWith(value);
}

/// New timed deadlines must exist on this device's local clock. A backup may
/// come from another time zone, so it only needs the calendar and format checks.
bool isValidDue(
  String value, {
  required bool allowTime,
  bool checkLocalTime = true,
}) {
  if (value.length == 10) return isValidDay(value);
  if (!allowTime || value.length != 16) return false;
  final date = DateTime.tryParse(checkLocalTime ? value : '${value}Z');
  return date != null && date.toIso8601String().startsWith(value);
}
