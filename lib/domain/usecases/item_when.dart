import '../../core/day.dart';
import '../../core/parse.dart';

/// **When** a plan item asks for work (`R3`), as a table of dated rows rather
/// than four parallel fields.
///
/// The shape it replaces — `unitsPerDay`, `weekdayAmounts`, `dateAmounts`,
/// `dayTypeAmounts` — could say "usually 3, on Friday 1, on 2026-05-01 nothing",
/// and then had nowhere to put the fourth thing users actually ask for: *"just
/// this week, while I'm away, do 1."* That is not a date and not a weekday; it is
/// a fewer-or-more that lasts until it stops. And the four fields disagreed about
/// precedence in ways nobody had written down, so the answer depended on which
/// chain the caller happened to build.
///
/// Here every way of saying "when" is one row, and one rule picks the winner:
///
/// ```
/// date  >  range  >  weekday  >  dayType  >  any
///   4        3          2           1       0     ← specificity
/// ```
///
/// More specific wins, and among equally specific rows the **later one** wins, so
/// a row added yesterday can overlay the one added last month without deleting it
/// (`R17`: correct by adding, never by rewriting history).
enum WhenKind {
  /// One named day.
  date,

  /// A run of days, inclusive.
  range,

  /// A weekday — Shabbos, Monday.
  weekday,

  /// A kind of day the user marked: Yom Tov, a fast, a day off (`R15`).
  dayType,

  /// Everything else, the plan's ordinary rate.
  any,
}

/// One row of the table: a condition, and what it says the amount is.
class WhenRow {
  const WhenRow({
    required this.kind,
    required this.amount,
    this.date,
    this.from,
    this.to,
    this.weekday,
    this.dayType,
    this.add = false,
  });

  final WhenKind kind;

  /// The amount on a matching day. Meaning depends on [add].
  final int amount;

  final DateTime? date;
  final DateTime? from;
  final DateTime? to;

  /// `DateTime.monday` … `DateTime.sunday`.
  final int? weekday;

  /// A [Kind] id — a day type the user owns.
  final String? dayType;

  /// **Set** replaces the amount; **add** adjusts it. A one-day adjustment (`R17`)
  /// is an `add` on a one-day range, and it composes with the plan's own rate
  /// instead of contradicting it.
  final bool add;

  /// 0..4, higher is more specific. `WhenKind.values` is ordered to match.
  int get specificity => 4 - kind.index;

  /// Whether this row speaks about [day].
  bool matches(Day day, Set<String> dayTypes) => switch (kind) {
    WhenKind.date => date != null && Day.of(date!) == day,
    WhenKind.range =>
      from != null && to != null && Day.of(from!) <= day && day <= Day.of(to!),
    WhenKind.weekday => weekday != null && day.weekday == weekday,
    WhenKind.dayType => dayType != null && dayTypes.contains(dayType),
    WhenKind.any => true,
  };

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'amount': amount,
    if (date != null) 'date': _ymd(date!),
    if (from != null) 'from': _ymd(from!),
    if (to != null) 'to': _ymd(to!),
    if (weekday != null) 'weekday': weekday,
    if (dayType != null) 'dayType': dayType,
    if (add) 'add': true,
  };

  static WhenRow fromJson(Map<String, dynamic> json) => WhenRow(
    kind: WhenKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => WhenKind.any,
    ),
    amount: (json['amount'] as num?)?.toInt() ?? 0,
    date: _parse(json['date']),
    from: _parse(json['from']),
    to: _parse(json['to']),
    weekday: (json['weekday'] as num?)?.toInt(),
    dayType: json['dayType'] as String?,
    add: json['add'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is WhenRow &&
      other.kind == kind &&
      other.amount == amount &&
      other.date == date &&
      other.from == from &&
      other.to == to &&
      other.weekday == weekday &&
      other.dayType == dayType &&
      other.add == add;

  @override
  int get hashCode =>
      Object.hash(kind, amount, date, from, to, weekday, dayType, add);

  @override
  String toString() => 'WhenRow(${kind.name}, $amount${add ? ' add' : ''})';
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime? _parse(Object? v) {
  if (v is! String) return null;
  final p = v.split('-');
  if (p.length != 3) return null;
  final y = positiveInt(p[0]);
  final m = positiveInt(p[1]);
  final d = positiveInt(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// The whole table for one item, and the one rule that reads it.
class WhenTable {
  const WhenTable(this.rows);

  final List<WhenRow> rows;

  static const empty = WhenTable([]);

  /// The table's `set` rows, seen as the three maps an editor shows: weekday,
  /// named date, and kind of day.
  ///
  /// **A view for the editors, not a second source of truth.** The advanced
  /// editor and the plan editor each present these amounts as three small maps,
  /// and it is better for them to read those maps off the one table than to keep
  /// their own copy of the plan's amounts. `add` rows are not in the view: the
  /// editors do not author them, and a correction folded into a field the user is
  /// typing into would silently become a `set`.
  Map<int, int> get byWeekday => {
    for (final r in rows)
      if (!r.add && r.kind == WhenKind.weekday && r.weekday != null)
        r.weekday!: r.amount,
  };

  Map<Day, int> get byDate => {
    for (final r in rows)
      if (!r.add && r.kind == WhenKind.date && r.date != null)
        Day.of(r.date!): r.amount,
  };

  Map<String, int> get byDayType => {
    for (final r in rows)
      if (!r.add && r.kind == WhenKind.dayType && r.dayType != null)
        r.dayType!: r.amount,
  };

  /// The table's `set` **runs of days**, in the order they were added.
  ///
  /// A list rather than a map because runs overlap on purpose — "the week I am
  /// away" and "the week of the chasunah" can both be true on a Thursday — and
  /// the later row wins, which is the table's own rule for equally specific
  /// rows. Keying them by a day would have to pick one.
  List<WhenRow> get byRange => [
    for (final r in rows)
      if (!r.add && r.kind == WhenKind.range && r.from != null && r.to != null) r,
  ];

  /// The inverse of [byWeekday], [byDate] and [byDayType]: one table from the
  /// three maps an editor holds.
  ///
  /// Rows come out in precedence order — dates, runs, weekdays, then kinds — so
  /// that a file written by an editor reads the way the precedence suggests.
  ///
  /// **A row the editor does not show is carried across, not dropped**: an `add`
  /// row (a correction it cannot author) and an `any` row (the plan's own base,
  /// which the app states as [LearningPlan.unitsPerDay] and an imported file may
  /// state here instead). An editor that deletes what it cannot draw would turn
  /// saving an unrelated change into a schedule change.
  static WhenTable ofParts({
    Map<int, int> weekdays = const {},
    Map<Day, int> dates = const {},
    Map<String, int> kinds = const {},
    List<WhenRow> ranges = const [],
    WhenTable keep = empty,
  }) => WhenTable([
    for (final e in dates.entries)
      WhenRow(
        kind: WhenKind.date,
        amount: e.value,
        date: e.key.midnight,
      ),
    // Runs before weekdays, because a run is more specific than a weekday and the
    // file should read the way the precedence does.
    for (final r in ranges)
      WhenRow(
        kind: WhenKind.range,
        amount: r.amount,
        from: r.from,
        to: r.to,
      ),
    for (final e in weekdays.entries)
      WhenRow(kind: WhenKind.weekday, amount: e.value, weekday: e.key),
    for (final e in kinds.entries)
      WhenRow(kind: WhenKind.dayType, amount: e.value, dayType: e.key),
    for (final r in keep.rows)
      if (r.add || r.kind == WhenKind.any) r,
  ]);

  /// What this item asks for on [day], given [dayTypes] in force.
  ///
  /// Reads the table literally: the most specific matching row decides the
  /// amount, `set` rows replace it, `add` rows adjust it, and among equally
  /// specific rows the **last** one added wins. Returns [fallback] when nothing
  /// matches, which is how an item with no rows keeps the plan's rate.
  int amountFor(Day day, Set<String> dayTypes, {required int fallback}) {
    // Two questions, answered separately, because they are not the same question.
    //
    // **What is the amount?** The most specific matching `set` row, and among
    // equals the last one added — so a correction overlays rather than edits.
    WhenRow? setter;
    for (final row in rows) {
      if (row.add || !row.matches(day, dayTypes)) continue;
      if (setter == null || row.specificity >= setter.specificity) setter = row;
    }
    var amount = setter?.amount ?? fallback;

    // **What adjustments apply?** All of them, whatever their specificity. "One
    // more than whatever else applies this week" is a statement about the week,
    // not a competing answer about Friday, so a more specific `set` does not
    // silence it. Summing is the only composition that satisfies both that and
    // the ordinary case of a single `set` row.
    for (final row in rows) {
      if (row.add && row.matches(day, dayTypes)) amount += row.amount;
    }
    return amount < 0 ? 0 : amount;
  }

  List<Map<String, dynamic>> toJson() => [for (final r in rows) r.toJson()];

  static WhenTable fromJson(Object? json) => WhenTable([
    if (json is List)
      for (final e in json)
        if (e is Map) WhenRow.fromJson(e.cast<String, dynamic>()),
  ]);

  @override
  bool operator ==(Object other) =>
      other is WhenTable &&
      other.rows.length == rows.length &&
      List.generate(
        rows.length,
        (i) => rows[i] == other.rows[i],
      ).every((e) => e);

  @override
  int get hashCode => Object.hashAll(rows);
}
