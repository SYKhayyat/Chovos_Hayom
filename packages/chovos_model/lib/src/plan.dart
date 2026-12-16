import 'day.dart';
import 'kind.dart';
import 'log.dart';
import 'unit_scheme.dart';

/// What a plan does about a day it did not finish.
///
/// The two active modes look like opposite policies and are the same question — *where does the
/// shortfall go?* — answered in units or in days. Behavioural, so an enum: kinds are the user's
/// vocabulary, enums are the app's behaviour.
enum Spillover {
  ignore,

  /// The uncompleted units roll into the next day, so the ask grows.
  catchUp,

  /// The schedule moves instead: the same work, a later finish. **The ask is identical to
  /// [catchUp] today** — only the projection differs, and that projection is not yet implemented
  /// here. Kept in the enum so the shape is not lost; see the implementation audit.
  slide,
}

/// How a row combines with the row that won.
enum RowOp { set, add }

/// What a row asks for: a count of units, or the rest of a boundary (`R25`).
sealed class Amount {
  const Amount();
}

class CountAmount extends Amount {
  const CountAmount(this.units);
  final int units;

  @override
  bool operator ==(Object other) => other is CountAmount && other.units == units;

  @override
  int get hashCode => units.hashCode;

  @override
  String toString() => '$units';
}

class BoundaryAmount extends Amount {
  const BoundaryAmount(this.boundary);
  final String boundary;

  @override
  bool operator ==(Object other) =>
      other is BoundaryAmount && other.boundary == boundary;

  @override
  int get hashCode => boundary.hashCode;

  @override
  String toString() => 'until $boundary';
}

/// When a row fires. The five kinds are a total order of specificity:
/// `date` > `range` > `weekday` > `daytype` > `any` — the narrower fact wins (`R15`).
sealed class When {
  const When();

  /// Higher is narrower.
  int get specificity;
}

class AnyDay extends When {
  const AnyDay();
  @override
  int get specificity => 0;
}

class OnDayKind extends When {
  const OnDayKind(this.kindId);
  final String kindId;
  @override
  int get specificity => 1;
}

class OnWeekday extends When {
  const OnWeekday(this.weekday);
  final int weekday;

  @override
  int get specificity => 2;

  @override
  String toString() => 'weekday $weekday';
}

class OnRange extends When {
  const OnRange(this.from, this.to);
  final Day from;
  final Day to;
  @override
  int get specificity => 3;

  @override
  String toString() => 'range $from..$to';
}

class OnDate extends When {
  const OnDate(this.day);
  final Day day;
  @override
  int get specificity => 4;

  @override
  String toString() => 'date $day';
}

/// The nth day of the Gregorian month — "the first of the month" as a rule rather than
/// twelve dates, and the reason it is a kind of its own is that a plan saying it must keep
/// saying it next year without being rewritten.
class OnDayOfMonth extends When {
  const OnDayOfMonth(this.dayOfMonth);

  /// 1..31. A month too short has no such day, and those months simply skip it — which
  /// is what a person means by "the 31st", and why this is a rule rather than a count of
  /// days to add.
  final int dayOfMonth;

  @override
  int get specificity => 2;

  @override
  String toString() => 'day of month $dayOfMonth';
}

/// The nth day of a Hebrew month, or of every Hebrew month when [month] is null.
///
/// **The calendar is supplied, not known** (`R15`): this package has no Hebrew calendar
/// and must not grow one, so the caller hands in what the Hebrew date of a day is — the
/// same shape as [DayKinds], and for the same reason. A row of this kind matches only when
/// a Hebrew date was supplied, and never by guessing.
class OnHebrewDay extends When {
  const OnHebrewDay(this.day, {this.month});

  final int day;

  /// 1 = Nisan … 12/13 = Adar (or Adar II). Null means every month.
  final int? month;

  @override
  int get specificity => 2;

  @override
  String toString() => month == null ? 'Hebrew day $day' : 'Hebrew $day/$month';
}

/// The Hebrew date of a day, as the **caller** knows it (`R15`).
///
/// The model has no calendar: "the 15th of Adar" is a fact about the world the profile's
/// own machinery supplies, exactly like which days are bein hazmanim. A row that needs it
/// and is given nothing matches nothing, which is the honest answer rather than a guess.
typedef HebrewDate = ({int day, int? month}) Function(Day day);

/// One rule in an item's table.
///
/// **Rows are effective-dated** (`R16`): editing a rule does not overwrite it — the old row is closed
/// the day before and a new one is appended. A plan therefore has a history of what it asked, and the
/// past keeps the answer it was given. An adjustment is a row whose `from == to` (`R17`).
class Row {
  Row({
    required this.id,
    required this.itemId,
    required this.when,
    required this.op,
    required this.from,
    this.to,
    this.amount,
    this.adjustment = false,
  }) {
    if (to != null && to! < from) {
      throw ArgumentError('$id: a row cannot end before it starts');
    }
    if (adjustment && to != from) {
      throw ArgumentError('$id: an adjustment lasts exactly one day');
    }
  }

  final String id;
  final String itemId;
  final When when;
  final RowOp op;
  final Day from;
  final Day? to;
  final Amount? amount;
  final bool adjustment;

  bool inForceOn(Day day) => day >= from && (to == null || day <= to!);

  /// Whether this row's day is [onDay].
  ///
  /// [hebrewDate] is the calendar the caller can supply (`R15`): without it an
  /// [OnHebrewDay] row matches nothing, because a day the model cannot date is not a day
  /// it may claim a rule fired on.
  bool matches(
    Day onDay,
    Set<String> dayKinds, {
    HebrewDate? hebrewDate,
  }) {
    final w = when;
    return switch (w) {
      AnyDay() => true,
      OnDayKind(:final kindId) => dayKinds.contains(kindId),
      OnWeekday(:final weekday) => onDay.weekday == weekday,
      OnRange(:final from, :final to) => onDay >= from && onDay <= to,
      OnDate(:final day) => day == onDay,
      OnDayOfMonth(:final dayOfMonth) => onDay.dayOfMonth == dayOfMonth,
      OnHebrewDay(:final day, :final month) =>
        hebrewDate != null &&
            hebrewDate(onDay).day == day &&
            (month == null || hebrewDate(onDay).month == month),
    };
  }

  /// Position in the plan's own row order — the tie-break when two rows are equally specific.
  int ord = 0;

  Map<String, Object?> toJson() => {
        'id': id,
        'itemId': itemId,
        'when': _whenToJson(when),
        if (amount != null) 'amount': _amountToJson(amount!),
        'op': op.name,
        'from': from.toString(),
        if (to != null) 'to': to.toString(),
        if (adjustment) 'adjustment': true,
      };

  factory Row.fromJson(Map<String, Object?> json) => Row(
        id: json['id'] as String,
        itemId: json['itemId'] as String,
        when: _whenFromJson((json['when'] as Map).cast<String, Object?>()),
        op: RowOp.values.firstWhere(
          (o) => o.name == json['op'],
          orElse: () => throw FormatException('unknown op: ${json['op']}'),
        ),
        from: Day.parse(json['from'] as String),
        to: json['to'] == null ? null : Day.parse(json['to'] as String),
        amount: json['amount'] == null
            ? null
            : _amountFromJson(json['amount']),
        adjustment: json['adjustment'] == true,
      );

  /// Position in the plan's own row order — the tie-break when two rows are equally specific.
  int get order => ord;
}

Map<String, Object?> _whenToJson(When when) => switch (when) {
      AnyDay() => {'any': true},
      OnDayKind(:final kindId) => {'kindId': kindId},
      OnWeekday(:final weekday) => {'weekday': weekday},
      OnDayOfMonth(:final dayOfMonth) => {'dayOfMonth': dayOfMonth},
      OnHebrewDay(:final day, :final month) => {
          'hebrewDay': day,
          if (month != null) 'hebrewMonth': month,
        },
      OnRange(:final from, :final to) => {'range': [from.toString(), to.toString()]},
      OnDate(:final day) => {'date': day.toString()},
    };

When _whenFromJson(Map<String, Object?> json) {
  if (json['any'] == true) return const AnyDay();
  if (json['kindId'] != null) return OnDayKind(json['kindId'] as String);
  if (json['weekday'] != null) return OnWeekday(json['weekday'] as int);
  if (json['range'] != null) {
    final r = json['range'] as List<Object?>;
    return OnRange(Day.parse(r[0] as String), Day.parse(r[1] as String));
  }
  if (json['date'] != null) return OnDate(Day.parse(json['date'] as String));
  if (json['dayOfMonth'] != null) {
    return OnDayOfMonth(json['dayOfMonth'] as int);
  }
  if (json['hebrewDay'] != null) {
    return OnHebrewDay(
      json['hebrewDay'] as int,
      month: json['hebrewMonth'] as int?,
    );
  }
  throw FormatException('a row needs a when: $json');
}

Map<String, Object?> _amountToJson(Amount amount) => switch (amount) {
      CountAmount(:final units) => {'units': units},
      BoundaryAmount(:final boundary) => {'boundary': boundary},
    };

Amount _amountFromJson(Object? raw) {
  if (raw is int) return CountAmount(raw);
  final json = (raw as Map).cast<String, Object?>();
  if (json['units'] != null) return CountAmount(json['units'] as int);
  if (json['boundary'] != null) return BoundaryAmount(json['boundary'] as String);
  throw FormatException('unknown amount: $raw');
}

/// What a plan speaks about.
sealed class ItemScope {
  const ItemScope();
}

/// A node in the forest, in the primary unit. `startUnit`/`endUnit` are **amudim for Bavli even when
/// the editor was given dapim** (`R18`). A wrapping range repeats for ever (`R6`).
class NodeScope extends ItemScope {
  const NodeScope({
    required this.seferId,
    this.startUnit = 1,
    this.endUnit,
    this.wraps = false,
  });

  final String seferId;
  final int startUnit;
  final int? endUnit;
  final bool wraps;

  @override
  bool operator ==(Object other) =>
      other is NodeScope &&
      other.seferId == seferId &&
      other.startUnit == startUnit &&
      other.endUnit == endUnit &&
      other.wraps == wraps;

  @override
  int get hashCode => Object.hash(seferId, startUnit, endUnit, wraps);
}

/// A cycle is a scope, not an object (`R7`): its unit comes from the calendar, not from the plan's
/// own position — so it names the sefer it reads, and the caller supplies the unit for a day.
class CycleScope extends ItemScope {
  const CycleScope({required this.cycleId, required this.seferId});
  final String cycleId;
  final String seferId;
}

/// Review reads **marks**, never asks (`R5`): the units a plan learned whose most recent mark is at
/// least *w* days old, for each *w* (`R20`).
class ReviewScope extends ItemScope {
  const ReviewScope({required this.ofPlanId, required this.windows});

  final String ofPlanId;
  final List<int> windows;
}

/// A target, never a source of amounts (`R8`).
sealed class Pacing {
  const Pacing();
}

class AmountPerDay extends Pacing {
  const AmountPerDay(this.units);
  final int units;
}

class FinishBy extends Pacing {
  const FinishBy(this.day);
  final Day day;
}

class Item {
  Item({required this.id, required this.scope, this.pacing, this.label});
  final String id;
  final ItemScope scope;
  final Pacing? pacing;

  /// What to call this step on a screen — "Yoma", "Chumash". The catalog's own name is
  /// usually right and the label is the user's override, so this is display only: nothing
  /// in the model reads it, which is what keeps a rename from changing a schedule.
  final String? label;

  Map<String, Object?> toJson() => {
        'id': id,
        'scope': switch (scope) {
          NodeScope(:final seferId, :final startUnit, :final endUnit, :final wraps) => {
              'kind': 'node',
              'seferId': seferId,
              'startUnit': startUnit,
              if (endUnit != null) 'endUnit': endUnit,
              if (wraps) 'wraps': true,
            },
          CycleScope(:final cycleId, :final seferId) => {
              'kind': 'cycle',
              'cycleId': cycleId,
              'seferId': seferId,
            },
          ReviewScope(:final ofPlanId, :final windows) => {
              'kind': 'review',
              'ofPlanId': ofPlanId,
              'windows': windows,
            },
        },
        if (label != null) 'label': label,
        if (pacing != null) 'pacing': _pacingToJson(pacing!),
      };

  factory Item.fromJson(Map<String, Object?> json) {
    final raw = (json['scope'] as Map).cast<String, Object?>();
    return Item(
      id: json['id'] as String,
      label: json['label'] as String?,
      scope: switch (raw['kind']) {
        'node' => NodeScope(
            seferId: raw['seferId'] as String,
            startUnit: raw['startUnit'] as int? ?? 1,
            endUnit: raw['endUnit'] as int?,
            wraps: raw['wraps'] == true,
          ),
        'cycle' => CycleScope(
            cycleId: raw['cycleId'] as String,
            seferId: raw['seferId'] as String,
          ),
        'review' => ReviewScope(
            ofPlanId: raw['ofPlanId'] as String,
            windows: [for (final w in raw['windows'] as List<Object?>) w as int],
          ),
        final other => throw FormatException('unknown scope kind: $other'),
      },
      pacing: json['pacing'] == null
          ? null
          : _pacingFromJson((json['pacing'] as Map).cast<String, Object?>()),
    );
  }
}

Map<String, Object?> _pacingToJson(Pacing pacing) => switch (pacing) {
      AmountPerDay(:final units) => {'mode': 'amountPerDay', 'units': units},
      FinishBy(:final day) => {'mode': 'finishBy', 'day': day.toString()},
    };

Pacing _pacingFromJson(Map<String, Object?> json) => switch (json['mode']) {
      'amountPerDay' => AmountPerDay(json['units'] as int),
      'finishBy' => FinishBy(Day.parse(json['day'] as String)),
      final other => throw FormatException('unknown pacing: $other'),
    };

/// A plan: items, rows, one target, one spillover.
class Plan {
  Plan({
    required this.id,
    required this.name,
    required this.items,
    required this.rows,
    this.pacing,
    this.spillover = Spillover.ignore,
    this.startsOn,
  }) {
    _validate();
  }

  final String id;
  final String name;
  final List<Item> items;
  final List<Row> rows;
  final Pacing? pacing;
  final Spillover spillover;

  /// The day the user said the plan begins, when they said one.
  ///
  /// **A rate needs a denominator with a beginning.** Without it the window starts at the first
  /// mark, so a plan begun three weeks ago and worked on once reads as a brilliant streak instead
  /// of a plan that has stopped — the one question the plan screen is opened to answer. A start day
  /// in the future is not a slow plan either: nothing has begun, so there is no window at all.
  final Day? startsOn;

  void _validate() {
    final itemIds = <String>{};
    for (final item in items) {
      if (!itemIds.add(item.id)) {
        throw ArgumentError('$id: item ${item.id} appears twice');
      }
    }
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i]..ord = i;
      if (!itemIds.contains(row.itemId)) {
        throw ArgumentError('$id: row ${row.id} names missing item ${row.itemId}');
      }
      final item = itemById(row.itemId);
      if (item!.scope is ReviewScope && row.amount != null) {
        throw ArgumentError(
          '$id: row ${row.id} is on a review item and cannot carry an amount — '
          'on a derived scope the amount is the set (R21)',
        );
      }
    }
  }

  Item? itemById(String itemId) {
    for (final it in items) {
      if (it.id == itemId) return it;
    }
    return null;
  }

  List<Row> rowsFor(String itemId) => [
        for (final r in rows)
          if (r.itemId == itemId) r,
      ];

  /// Every primary unit this plan speaks about, in item order. `null` when any scope is unbounded
  /// (a wrapping item, a cycle) — an open-ended plan has no total, and that is not an error.
  List<UnitRef>? get coveredUnits {
    final out = <UnitRef>[];
    for (final item in items) {
      switch (item.scope) {
        case CycleScope():
          return null;
        case ReviewScope():
          // A review item is derived: it adds no units of its own to the total.
          continue;
        case NodeScope(:final seferId, :final startUnit, :final endUnit, :final wraps):
          if (wraps || endUnit == null) return null;
          for (var u = startUnit; u <= endUnit; u++) {
            out.add((seferId, u));
          }
      }
    }
    return out;
  }

  /// `R23`: a template is a plan you copy. Items and rows keep their shape, the dates shift, and the
  /// copy is a plan like any other — no template object, no flag.
  Plan duplicate({required String newId, String? newName, int shiftDays = 0}) {
    Day shift(Day d) => d.addDays(shiftDays);
    return Plan(
      id: newId,
      name: newName ?? '$name (copy)',
      spillover: spillover,
      pacing: switch (pacing) {
        FinishBy(:final day) => FinishBy(shift(day)),
        final other => other,
      },
      items: [
        for (final item in items)
          Item(
            id: '${item.id}~2',
            // A review item that reviewed this plan reviews the copy — otherwise a template would
            // quietly point at the plan it was copied from.
            scope: switch (item.scope) {
              ReviewScope(:final ofPlanId, :final windows) =>
                ReviewScope(ofPlanId: ofPlanId == id ? newId : ofPlanId, windows: windows),
              final other => other,
            },
            pacing: switch (item.pacing) {
              FinishBy(:final day) => FinishBy(shift(day)),
              final other => other,
            },
          ),
      ],
      rows: [
        for (final row in rows)
          Row(
            id: '${row.id}~2',
            itemId: '${row.itemId}~2',
            when: switch (row.when) {
              OnDate(:final day) => OnDate(shift(day)),
              OnRange(:final from, :final to) => OnRange(shift(from), shift(to)),
              final other => other,
            },
            op: row.op,
            from: shift(row.from),
            to: row.to == null ? null : shift(row.to!),
            amount: row.amount,
            adjustment: row.adjustment,
          ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'items': [for (final i in items) i.toJson()],
        'rows': [for (final r in rows) r.toJson()],
        if (pacing != null) 'pacing': _pacingToJson(pacing!),
        'spillover': spillover.name,
        if (startsOn != null) 'startsOn': startsOn.toString(),
      };

  factory Plan.fromJson(Map<String, Object?> json) => Plan(
        id: json['id'] as String,
        name: json['name'] as String,
        items: [
          for (final raw in json['items'] as List<Object?>)
            Item.fromJson((raw as Map).cast<String, Object?>()),
        ],
        rows: [
          for (final raw in json['rows'] as List<Object?>)
            Row.fromJson((raw as Map).cast<String, Object?>()),
        ],
        pacing: json['pacing'] == null
            ? null
            : _pacingFromJson((json['pacing'] as Map).cast<String, Object?>()),
        spillover: Spillover.values.firstWhere(
          (s) => s.name == (json['spillover'] ?? Spillover.ignore.name),
        ),
        startsOn: json['startsOn'] == null
            ? null
            : Day.parse(json['startsOn'] as String),
      );
}

/// The sefers a set of plans can see, by id.
/// The plans a scope can see. A review scope names the plan it reads, so resolution needs the set,
/// not one plan.
class PlanIndex {
  PlanIndex(Iterable<Plan> plans) : _byId = {for (final p in plans) p.id: p};
  final Map<String, Plan> _byId;

  Plan? operator [](String id) => _byId[id];

  Plan require(String id) {
    final p = _byId[id];
    if (p == null) throw StateError('no such plan: $id');
    return p;
  }

  Iterable<Plan> get all => _byId.values;
}

class SeferIndex {
  SeferIndex(Iterable<Sefer> sefers) : _byId = {for (final s in sefers) s.id: s};
  final Map<String, Sefer> _byId;

  Sefer? operator [](String id) => _byId[id];

  Sefer require(String id) {
    final s = _byId[id];
    if (s == null) throw StateError('no such sefer: $id');
    return s;
  }

  Iterable<Sefer> get all => _byId.values;
}

/// The kinds a plan's rows may name. Kept beside the plans because a rule that names a missing kind
/// is **inert and reported**, never silently dropped (`§2.3`).
class KindIndex {
  KindIndex(this.table);
  final KindTable table;

  bool has(String kindId) => table[kindId] != null;
}
