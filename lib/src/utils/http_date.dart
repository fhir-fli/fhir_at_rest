/// HTTP dates (`If-Modified-Since`, `Last-Modified`, `Retry-After`).
///
/// RFC 7231 §7.1.1.1 (rfc-editor.org/rfc/rfc7231.txt, read 2026-11-21): "A
/// recipient that parses a timestamp value in an HTTP header field MUST
/// accept all three HTTP-date formats. When a sender generates a header
/// field that contains one or more timestamps defined as HTTP-date, the
/// sender MUST generate those timestamps in the IMF-fixdate format." The
/// three: IMF-fixdate (`Sun, 06 Nov 1994 08:49:37 GMT`), rfc850
/// (`Sunday, 06-Nov-94 08:49:37 GMT`) and asctime
/// (`Sun Nov  6 08:49:37 1994`). FHIR's http.html points the Last-Modified
/// header at RFC 7232 §2.2, which uses this HTTP-date.
library;

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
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

/// [time] as an IMF-fixdate, in GMT. HTTP dates carry whole seconds, so
/// anything finer is dropped.
String formatHttpDate(DateTime time) {
  final t = time.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_days[t.weekday - 1]}, ${two(t.day)} ${_months[t.month - 1]} '
      '${t.year.toString().padLeft(4, '0')} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)} GMT';
}

final _imf = RegExp(
  r'^[A-Za-z]{3}, (\d{2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
);
final _rfc850 = RegExp(
  r'^[A-Za-z]+, (\d{2})-([A-Za-z]{3})-(\d{2}) (\d{2}):(\d{2}):(\d{2}) GMT$',
);
final _asctime = RegExp(
  r'^[A-Za-z]{3} ([A-Za-z]{3}) ([ \d]\d) (\d{2}):(\d{2}):(\d{2}) (\d{4})$',
);

/// The instant an HTTP date names, in UTC, or null when [text] is in none
/// of the three forms.
DateTime? parseHttpDate(String? text) {
  if (text == null) return null;
  final s = text.trim();
  var m = _imf.firstMatch(s);
  if (m != null) {
    return _utc(m[3]!, m[2]!, m[1]!, m[4]!, m[5]!, m[6]!);
  }
  m = _rfc850.firstMatch(s);
  if (m != null) {
    // RFC 7231 §7.1.1.1, read verbatim in rfc7231.txt: recipients "MUST
    // interpret a timestamp that appears to be more than 50 years in the
    // future as representing the most recent year in the past that had the
    // same last two digits."
    final yy = int.parse(m[3]!);
    final now = DateTime.now().toUtc().year;
    var year = (now ~/ 100) * 100 + yy;
    if (year > now + 50) year -= 100;
    return _utc('$year', m[2]!, m[1]!, m[4]!, m[5]!, m[6]!);
  }
  m = _asctime.firstMatch(s);
  if (m != null) {
    return _utc(m[6]!, m[1]!, m[2]!.trim(), m[3]!, m[4]!, m[5]!);
  }
  return null;
}

DateTime? _utc(String y, String mon, String d, String h, String mi, String s) {
  final month = _months.indexOf(mon) + 1;
  if (month == 0) return null;
  final t = DateTime.utc(
    int.parse(y),
    month,
    int.parse(d),
    int.parse(h),
    int.parse(mi),
    int.parse(s),
  );
  // DateTime rolls 31 Feb into March and hour 25 into the next day; such a
  // date is not an HTTP date.
  final same =
      t.day == int.parse(d) &&
      t.hour == int.parse(h) &&
      t.minute == int.parse(mi) &&
      t.second == int.parse(s);
  return same ? t : null;
}
