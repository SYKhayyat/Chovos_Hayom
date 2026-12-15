/// A calendar day — an integer, not a `DateTime`.
///
/// "Which day is this" is asked by the ledger, the rate, the review windows and the preview, so it
/// is answered once, here. `DateTime` cannot answer it: a duration is elapsed time and a calendar day
/// is 23, 24 or 25 hours of it, so `add(Duration(days: 1))` and `difference(...).inDays` are both
/// wrong twice a year. The ordinal is the thing that stays integer.
///
/// **Two ways back to a `DateTime`, and the difference is a timezone, not a style.** [date] is UTC
/// midnight — the (year, month, day) fields with no zone, which is what [year], [month], [weekday]
/// and every comparison read. [midnight] is *local* midnight on the device, which is what a date
/// picker and a stored timestamp want. The old app code had both under one name and got away with it
/// because the two agreed in most zones; keeping them apart is cheaper than discovering where they
/// do not.
class Day implements Comparable<Day> {
  /// Wraps a raw whole-day [ordinal]. Prefer [Day.of]; this is for arithmetic results
  /// and for tests that want to name a specific ordinal.
  const Day(this.ordinal);

  /// Days since 1970-01-01, proleptic, no timezone.
  final int ordinal;

  static const int _msPerDay = 86400000;

  /// The calendar day that contains [moment], read in [moment]'s own timezone.
  ///
  /// Routed through `DateTime.utc` so the result is a pure function of the (year, month,
  /// day) fields and nothing else — no offset, no DST, no dependence on the host's zone.
  factory Day.of(DateTime moment) =>
      Day(DateTime.utc(moment.year, moment.month, moment.day).millisecondsSinceEpoch ~/ _msPerDay);

  /// `YYYY-MM-DD`.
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

  /// UTC midnight: the day's fields, timezone-free. What every derivation reads.
  DateTime get date => DateTime.fromMillisecondsSinceEpoch(ordinal * _msPerDay, isUtc: true);

  /// **Local** midnight at the start of this day — the boundary back to `DateTime`, for
  /// display, for date pickers, and for comparing against an instant.
  ///
  /// The expensive direction: building a local `DateTime` forces a timezone conversion,
  /// ~230× the cost of the UTC form. Call it once per distinct day, at the edge; never
  /// inside a loop over the event log.
  DateTime get midnight => DateTime(date.year, date.month, date.day);

  int get year => date.year;
  int get month => date.month;
  int get dayOfMonth => date.day;

  /// Day of the week, **`DateTime.monday` … `DateTime.sunday` (1..7)**.
  ///
  /// The same numbering `DateTime` uses, because that is the vocabulary every picker and
  /// every stored weekday row in this app already speaks: a plan saying "5 on Sunday"
  /// holds 7, and a rule saying "on Shabbos" holds 6. Stored as an ordinal rather than
  /// read from a local `DateTime`, so a day reached by *counting* has the right weekday
  /// — 1970-01-01 was a Thursday, and the offset makes pre-epoch days correct too.
  int get weekday => date.weekday;

  /// True if [moment] falls on this calendar day.
  bool contains(DateTime moment) => Day.of(moment) == this;

  /// This day plus [n] calendar days. Never lands on 23:00 of the day before.
  Day addDays(int n) => Day(ordinal + n);

  /// This day plus [days]. Arithmetic reads as arithmetic in a plan's own code.
  Day operator +(int days) => Day(ordinal + days);

  /// This day minus [days] calendar days. The same arithmetic as [addDays], spelled the
  /// way the app's plans are spoken: "the day before", "a week ago".
  ///
  /// **`-` is arithmetic and the difference is [daysBetween]**, decided by which reading
  /// the code is full of: a schedule says `day - 1` far more often than it subtracts two
  /// days, and a type cannot mean both under one operator.
  Day operator -(int days) => Day(ordinal - days);

  /// Whole calendar days from [other] to this day — positive if this is later.
  ///
  /// **Exact, where `difference(…).inDays` truncates a 23-hour day to zero.** This is the
  /// operation that made the app distrust `DateTime` in the first place, so it has a name
  /// rather than an operator: `a - b` here would be a number of days, not a day.
  int daysBetween(Day other) => ordinal - other.ordinal;

  bool operator <(Day o) => ordinal < o.ordinal;
  bool operator <=(Day o) => ordinal <= o.ordinal;
  bool operator >(Day o) => ordinal > o.ordinal;
  bool operator >=(Day o) => ordinal >= o.ordinal;

  /// ISO `YYYY-MM-DD`. Diagnostics and stored keys only — a user-facing date goes through
  /// the app's own display, which also speaks the Hebrew calendar.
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
