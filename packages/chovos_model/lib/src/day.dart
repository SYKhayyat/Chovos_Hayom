/// A calendar day — an integer, not a `DateTime`.
///
/// "Which day is this" is asked by the ledger, the rate, the review windows and the preview, so it
/// is answered once, here. `DateTime` cannot answer it: a duration is elapsed time and a calendar day
/// is 23, 24 or 25 hours of it, so `add(Duration(days: 1))` and `difference(...).inDays` are both
/// wrong twice a year. The ordinal is the thing that stays integer.
class Day implements Comparable<Day> {
  const Day(this.ordinal);

  /// Days since 1970-01-01, proleptic, no timezone.
  final int ordinal;

  static const int _msPerDay = 86400000;

  factory Day.of(DateTime when) =>
      Day(DateTime.utc(when.year, when.month, when.day).millisecondsSinceEpoch ~/ _msPerDay);

  factory Day.parse(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) throw FormatException('not a day: $iso');
    final y = int.parse(parts[0]);
    final m = int.parse(parts[1]);
    final d = int.parse(parts[2]);
    return Day(
      DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ _msPerDay,
    );
  }

  static Day? tryParse(String iso) {
    try {
      return Day.parse(iso);
    } on Object {
      return null;
    }
  }

  DateTime get date =>
      DateTime.fromMillisecondsSinceEpoch(ordinal * _msPerDay, isUtc: true);

  int get year => date.year;
  int get month => date.month;
  int get dayOfMonth => date.day;

  /// 0 = Sunday … 6 = Saturday. The plan's rows use this numbering (`weekday: 6` is Shabbos).
  int get weekday => date.weekday % 7;

  Day addDays(int n) => Day(ordinal + n);

  /// Difference in whole days. The only arithmetic a day supports.
  int operator -(Day other) => ordinal - other.ordinal;

  bool operator <(Day o) => ordinal < o.ordinal;
  bool operator <=(Day o) => ordinal <= o.ordinal;
  bool operator >(Day o) => ordinal > o.ordinal;
  bool operator >=(Day o) => ordinal >= o.ordinal;

  @override
  String toString() {
    final d = date;
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  @override
  bool operator ==(Object other) => other is Day && other.ordinal == ordinal;

  @override
  int get hashCode => ordinal.hashCode;

  @override
  int compareTo(Day other) => ordinal.compareTo(other.ordinal);
}
