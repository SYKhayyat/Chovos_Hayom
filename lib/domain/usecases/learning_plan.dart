import 'package:chovos_hayom/core/day.dart';

import 'item_when.dart';
import 'plan_review.dart';
import 'recurrence.dart';
import '../../core/equality.dart';

/// One thing a plan schedules: a recurrence rule, and what it schedules when
/// it fires.
///
/// [targetNodeId] names the catalog node the assignment is about; the planner
/// does not yet say *which unit* of that node — the sequential fold that
/// answers "what unit is due" is a later phase. This phase is the *when*.
class PlanAssignment {
  const PlanAssignment({
    required this.id,
    required this.rule,
    this.targetNodeId,
    this.unitsPerFiring = 1,
    this.label,
  });

  final String id;
  final RecurrenceRule rule;

  /// Catalog node this assignment schedules learning of, if any.
  final String? targetNodeId;

  /// How many units a firing day calls for.
  final int unitsPerFiring;

  /// A human note (e.g. "after Shacharis"). Purely descriptive.
  final String? label;

  Map<String, dynamic> toJson() => {
    'id': id,
    'rule': rule.toJson(),
    if (targetNodeId != null) 'targetNodeId': targetNodeId,
    'unitsPerFiring': unitsPerFiring,
    if (label != null) 'label': label,
  };

  factory PlanAssignment.fromJson(Map<String, dynamic> json) {
    final units = (json['unitsPerFiring'] as num?)?.toInt() ?? 1;
    if (units < 1) {
      throw const FormatException('unitsPerFiring must be at least 1');
    }
    return PlanAssignment(
      id: json['id'] as String,
      rule: RecurrenceRule.fromJson(
        (json['rule'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
      ),
      targetNodeId: json['targetNodeId'] as String?,
      unitsPerFiring: units,
      label: json['label'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlanAssignment &&
      other.id == id &&
      other.rule == rule &&
      other.targetNodeId == targetNodeId &&
      other.unitsPerFiring == unitsPerFiring &&
      other.label == label;

  @override
  int get hashCode =>
      Object.hash(id, rule, targetNodeId, unitsPerFiring, label);
}

class PlanOverride {
  const PlanOverride({
    required this.assignmentId,
    required this.from,
    required this.to,
  });

  final String assignmentId;
  final Day from;
  final Day to;

  Map<String, dynamic> toJson() => {
    'assignmentId': assignmentId,
    'from': from.toString(),
    'to': to.toString(),
  };

  factory PlanOverride.fromJson(Map<String, dynamic> json) => PlanOverride(
    assignmentId: json['assignmentId'] as String,
    from: Day.of(DateTime.parse(json['from'] as String)),
    to: Day.of(DateTime.parse(json['to'] as String)),
  );

  @override
  bool operator ==(Object other) =>
      other is PlanOverride &&
      other.assignmentId == assignmentId &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(assignmentId, from, to);
}

/// The plan half. A plan fires on a day when any assignment's rule matches;
/// overlapping assignments all fire.
/// One sefer in a plan's chain — "Yoma, then Sukkah, then Chagigah, then Moed".
///
/// **A chain, not a set of [PlanAssignment]s.** An assignment says *when*
/// something fires and may overlap freely; an item says *what comes next*, and
/// the order is the whole point. Keeping them separate is what lets a plan say
/// "ten a day, daily" (the assignment) and "work through these four in this
/// order" (the items) without either overloading the other.
class PlanItem {
  const PlanItem({
    required this.id,
    required this.nodeId,
    this.label,
    this.startUnit,
    this.endUnit,
    this.wrapsRange = false,
    this.when = WhenTable.empty,
  });

  final String id;

  /// The catalog node this item works through. Stored by id so the sequence
  /// survives the node being renamed.
  final String nodeId;

  /// An optional display name for the step, when the catalog's is not what the
  /// user wants to read.
  final String? label;

  /// First unit of the range this item covers, or null for the sefer's own
  /// first unit. Null is not zero: a sefer whose units are numbered from 2 has
  /// no unit 0, and treating "unspecified" as 0 would be a range that starts
  /// outside the sefer.
  final int? startUnit;

  /// Last unit of the range, or null for **no end** — a plan that simply
  /// continues. This is the difference between a finite plan and an infinite
  /// one, and it is why an endless plan reports a bare count rather than a
  /// fraction (see `PlanProgress.totalUnits`).
  final int? endUnit;

  /// Whether the range is circular, so that reaching its end returns to its
  /// start rather than ending the run.
  ///
  /// **This is not the same as [LearningPlan.flowsToNextItem].** That one asks
  /// *which sefer comes next*; this one asks *whether the range or the chain
  /// starts over*. They are orthogonal, and collapsing them would lose a real
  /// case: a single-sefer plan with no chain and no "continue" anywhere in it
  /// can still wrap its own range, going 25 → 2 across a 2-25 range.
  final bool wrapsRange;

  /// **When this item asks** (`R3`), as rows rather than fields: a date, a run of
  /// days, a weekday, a kind of day, or any day, with `set` and `add` rows
  /// composed by one rule.
  ///
  /// Empty is not the same as "no amount". An item with no rows is an item that
  /// has not said when it asks, and the plan's own rate answers — which is why
  /// this defaults to empty and why `DayAmount` reads it before the plan's older
  /// fields rather than instead of them. Deleting those fields is the commit
  /// that follows, once every reader has moved.
  final WhenTable when;

  /// True when this item has no end, and so is an endless range.
  bool get isOpenEnded => endUnit == null;

  /// This item with a different `when` table. Its one user is the legacy import
  /// in [LearningPlan.fromJson], which has to put the plan's old per-weekday and
  /// per-date amounts somewhere now that amounts are rows.
  PlanItem withWhen(WhenTable table) => PlanItem(
    id: id,
    nodeId: nodeId,
    label: label,
    startUnit: startUnit,
    endUnit: endUnit,
    wrapsRange: wrapsRange,
    when: table,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'nodeId': nodeId,
    if (label != null) 'label': label,
    if (startUnit != null) 'startUnit': startUnit,
    if (endUnit != null) 'endUnit': endUnit,
    if (wrapsRange) 'wrapsRange': true,
    if (when.rows.isNotEmpty) 'when': when.toJson(),
  };

  factory PlanItem.fromJson(Map<String, dynamic> json) {
    final start = _unit(json['startUnit'], 'startUnit');
    final end = _unit(json['endUnit'], 'endUnit');
    // The one bound check that needs no catalog. A range of 20-10 is malformed
    // against any sefer, and letting it through would produce a range whose
    // `length` is negative — a total that is quietly wrong rather than refused.
    if (start != null && end != null && end < start) {
      throw FormatException('endUnit ($end) is before startUnit ($start)');
    }
    return PlanItem(
      id: json['id'] as String,
      nodeId: json['nodeId'] as String,
      label: json['label'] as String?,
      startUnit: start,
      endUnit: end,
      wrapsRange: json['wrapsRange'] == true,
      when: WhenTable.fromJson(json['when']),
    );
  }

  /// A unit index is validated at the boundary rather than trusted, because an
  /// impossible one is a setting the user believes is in force and that never
  /// fires — the failure this whole feature is most able to produce. Whether it
  /// falls *inside* the sefer is a question about the catalog, answered by
  /// `PlanRange.resolve`.
  ///
  /// **`startUnit` is refused outright at zero**, and `endUnit` is refused when
  /// it precedes the start, because both are knowable without a catalog: a range
  /// of 0-5, or of 20-10, is malformed whatever sefer it is attached to. A range
  /// that merely runs past the end of *this* sefer is a different question and is
  /// answered where the sefer is known.
  static int? _unit(Object? raw, String what) {
    if (raw == null) return null;
    final value = (raw as num).toInt();
    if (value < 0) throw FormatException('$what must not be negative');
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is PlanItem &&
      other.id == id &&
      other.nodeId == nodeId &&
      other.label == label &&
      other.startUnit == startUnit &&
      other.endUnit == endUnit &&
      other.wrapsRange == wrapsRange;

  @override
  int get hashCode =>
      Object.hash(id, nodeId, label, startUnit, endUnit, wrapsRange);
}

/// How a plan paces itself: **either** an amount per day, **or** a date it must
/// finish by.
///
/// A sealed union rather than two nullable fields, so the mutual exclusion is a
/// property of the *type* and not a convention every call site has to remember.
/// Letting both be set invites a plan that contradicts itself, and the two are
/// answers to the same question asked twice.
sealed class PlanPacing {
  const PlanPacing();

  /// An amount per day, or null when this plan is paced by its finish date.
  int? get unitsPerDay => null;

  /// A day the run must be finished by, or null when it is paced per day.
  Day? get finishDay => null;

  /// True when this plan has an end it is working towards — the only case in
  /// which a fraction means anything.
  bool get hasTarget => finishDay != null;

  Map<String, dynamic> toJson();

  factory PlanPacing.fromJson(Map<String, dynamic> json) =>
      switch (json['mode']) {
        'amountPerDay' => AmountPerDay(_amount(json)),
        'finishBy' => FinishBy(
          Day.of(DateTime.parse(json['finishDay'] as String)),
        ),
        _ => throw FormatException(
          'unknown pacing mode: ${json['mode']} — expected '
          '"amountPerDay" or "finishBy"',
        ),
      };

  /// Refuses a negative amount, as the planner does everywhere else.
  ///
  /// Not new validation so much as the same rule reaching this field: a plan
  /// asking for a negative number of units a day is a schedule nobody can
  /// satisfy, and accepting it would put the nonsense past the boundary where
  /// everything else is refused.
  static int _amount(Map<String, dynamic> json) {
    final value = (json['unitsPerDay'] as num?)?.toInt();
    if (value == null) {
      throw const FormatException('amountPerDay pacing needs a unitsPerDay');
    }
    if (value < 0) {
      throw FormatException('unitsPerDay must not be negative, got $value');
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType && _same(other as PlanPacing);

  bool _same(PlanPacing other);

  @override
  int get hashCode => Object.hash(runtimeType, unitsPerDay, finishDay);
}

/// "N a day." The plan has no date it is racing.
class AmountPerDay extends PlanPacing {
  const AmountPerDay(this.unitsPerDay);

  @override
  final int unitsPerDay;

  @override
  Map<String, dynamic> toJson() => {
    'mode': 'amountPerDay',
    'unitsPerDay': unitsPerDay,
  };

  factory AmountPerDay.fromJson(Map<String, dynamic> json) =>
      AmountPerDay(PlanPacing.fromJson(json).unitsPerDay!);

  @override
  bool _same(PlanPacing other) =>
      other is AmountPerDay && other.unitsPerDay == unitsPerDay;

  @override
  String toString() => 'AmountPerDay($unitsPerDay)';
}

/// "Finished by this day." The amount per day is whatever the run needs.
class FinishBy extends PlanPacing {
  const FinishBy(this.finishDay);

  @override
  final Day finishDay;

  @override
  Map<String, dynamic> toJson() => {
    'mode': 'finishBy',
    'finishDay': finishDay.toString(),
  };

  factory FinishBy.fromJson(Map<String, dynamic> json) =>
      FinishBy(PlanPacing.fromJson(json).finishDay!);

  @override
  bool _same(PlanPacing other) =>
      other is FinishBy && other.finishDay == finishDay;

  @override
  String toString() => 'FinishBy($finishDay)';
}

/// What a plan does about a day it did not finish.
///
/// The two active modes look like opposite policies and are really the same
/// question — *where does the shortfall go?* — answered in units or in days.
enum SpilloverMode {
  /// The schedule is a plan. A day that was not finished is simply not finished;
  /// nothing downstream moves. This is the default, and the only mode that needs
  /// no arithmetic at all.
  ignore,

  /// The uncompleted units roll into the next day, so the daily target grows
  /// until the backlog clears. The finish date stays where the plan said it would
  /// be; the cost is a day where you owe more than you planned.
  ///
  /// Right for a short plan — Chulljuna is two days long, and skipping one
  /// without also making it up means never finishing it.
  catchUp,

  /// The daily amount never grows, and the whole schedule slides later by the
  /// shortfall instead. The cost is a later finish date rather than a heavier
  /// day.
  ///
  /// Right for a fast plan — nobody wants a 14-daf Daf Yomi day because they
  /// missed a Thursday, and sliding the finish is the cheaper trade.
  slide,
}

class LearningPlan {
  const LearningPlan({
    required this.id,
    required this.name,
    this.assignments = const [],
    this.overrides = const [],
    this.displayCalendar = RuleCalendar.gregorian,
    this.unitsPerDay = 1,
    this.weekdayAmounts = const {},
    this.dateAmounts = const {},
    this.dayTypeAmounts = const {},
    this.spillover = SpilloverMode.ignore,
    this.items = const [],
    this.flowsToNextItem = false,
    this.startDay,
    this.pacing = const AmountPerDay(1),
    this.review,
  });

  final String id;
  final String name;
  final List<PlanAssignment> assignments;
  final List<PlanOverride> overrides;

  /// The calendar a plan's days are shown in by default. A rule may still
  /// declare its own (see [RecurrenceRule].calendar).
  final RuleCalendar displayCalendar;

  /// The plan's base daily target: how many units a plain firing day asks for.
  ///
  /// Distinct from [PlanAssignment.unitsPerFiring], which is what *one
  /// assignment* calls for. This is the plan-wide figure the calendar and the
  /// projection read, so a plan can state "ten a day" once and have every day
  /// answer that unless an override says otherwise.
  final int unitsPerDay;

  /// `DateTime.monday` (1) .. `DateTime.sunday` (7) -> amount, for **arbitrary
  /// subsets**: Tuesday alone, Tuesday *and* Thursday, Shabbos, any combination.
  /// Not just the weekday/Shabbos split, because a user who wants "lighter on
  /// Tuesdays" is the common case and a two-way flag cannot say it.
  ///
  /// A value of `0` is legal and means "nothing on this weekday".
  final Map<int, int> weekdayAmounts;

  /// A specific [Day] -> amount, for one-off differences: a holiday, a sick day,
  /// the second day of Rosh Hashanah, a doubled day.
  ///
  /// **This is also how a day off is expressed** — an amount of `0` for that
  /// date. There is deliberately no separate day-off flag: a flag and an amount
  /// would be two ways to say the same thing, and the two could disagree, leaving
  /// a day that is both "off" and "asking for units" with no way to tell which
  /// one won.
  final Map<Day, int> dateAmounts;

  /// A kind of day's id -> amount, for a plan that speaks about "bein hazmanim"
  /// or "a Yom Tov" itself rather than about named dates.
  ///
  /// **A day type is user data, so the key is a name the user chose**, not an
  /// enum the app ships (`docs/SCHEDULE-MODEL.md` §2.3). Nothing here knows what
  /// a "bein hazmanim" is: the profile says which days carry it, and the plan
  /// says what to do on one.
  ///
  /// Precedence sits **below** a weekday and **above** the base amount: a named
  /// date is the most specific statement a user can make, a weekday next, then a
  /// kind of day, then the everyday figure. Two kinds on one day that both carry
  /// an amount is resolved by the plan's own order — the last entry in this map
  /// that is in force wins — because a plan already answers "which of my rows
  /// speaks for this day" by listing them in the order the user wrote them.
  ///
  /// A value of `0` is legal and means "nothing on this kind of day", exactly as
  /// it does for a weekday and a date.
  final Map<String, int> dayTypeAmounts;

  /// What this plan does about a day it does not finish. See [SpilloverMode].
  final SpilloverMode spillover;

  /// The seferim this plan works through, in order. Empty means the plan has no
  /// sequence and the position is just "the assignment's target".
  final List<PlanItem> items;

  /// Whether finishing one item starts the next, or the plan stops there.
  ///
  /// Off by default: a plan that lists four seferim and is told to stop at the
  /// first is expressing a real intention (learn Yoma, then decide), and
  /// defaulting to flowing on would quietly discard it.
  ///
  /// **This is the chain-level wrap, and it is not [PlanItem.wrapsRange].**
  /// That one is whether a range starts over; this one is which sefer comes
  /// next. See [PlanItem.wrapsRange] for why they cannot be one setting.
  final bool flowsToNextItem;

  /// When the run begins, or null to mean **today**.
  ///
  /// Null rather than a stored day so that "starts today" stays true: a plan
  /// created this morning and opened this evening means the same thing by both
  /// readings, and freezing the day would make the second one a different plan.
  final Day? startDay;

  /// How this plan paces itself — an amount per day, or a finish date, never
  /// both. See [PlanPacing].
  final PlanPacing pacing;

  /// When this plan would like its recent work reviewed, and how far back that
  /// reaches — or null, which is a real answer meaning **this plan asks for no
  /// review** (#50).
  ///
  /// **A statement about something the plan did, not a schedule to run.** The
  /// log records the reviews that happened; this says which ones would be worth
  /// having, and nothing is written when the day comes round.
  final PlanReview? review;

  /// True once [startDay] has arrived. Null means today, so this is
  /// `startDay == null || !today.isBefore(startDay!)`.
  bool startsOn(Day day) => startDay == null || !(day < startDay!);

  bool get hasHebrewRules =>
      assignments.any((a) => a.rule.calendar == RuleCalendar.hebrew);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'displayCalendar': displayCalendar.name,
    'assignments': [for (final a in assignments) a.toJson()],
    'overrides': [for (final o in overrides) o.toJson()],
    'unitsPerDay': unitsPerDay,
    'spillover': spillover.name,
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
    'flowsToNextItem': flowsToNextItem,
    // Omitted when null, which is "today". See [startDay].
    if (startDay != null) 'startDay': startDay.toString(),
    'pacing': pacing.toJson(),
    if (review != null) 'review': review!.toJson(),
    if (weekdayAmounts.isNotEmpty)
      'weekdayAmounts': {
        for (final e in weekdayAmounts.entries) '${e.key}': e.value,
      },
    if (dayTypeAmounts.isNotEmpty) 'dayTypeAmounts': {...dayTypeAmounts},
    if (dateAmounts.isNotEmpty)
      'dateAmounts': {
        // Keyed by ISO `YYYY-MM-DD`, the same shape `PlanOverride` uses and
        // the only string form of a day that survives a round trip.
        for (final e in dateAmounts.entries) e.key.toString(): e.value,
      },
  };

  factory LearningPlan.fromJson(Map<String, dynamic> json) {
    final unitsPerDay = (json['unitsPerDay'] as num?)?.toInt() ?? 1;
    if (unitsPerDay < 0) {
      throw const FormatException('unitsPerDay must not be negative');
    }
    return LearningPlan(
      id: json['id'] as String,
      name: json['name'] as String,
      displayCalendar: RuleCalendar.values.firstWhere(
        (c) => c.name == json['displayCalendar'],
        orElse: () => RuleCalendar.gregorian,
      ),
      assignments: [
        for (final a in (json['assignments'] as List<dynamic>? ?? const []))
          PlanAssignment.fromJson(
            (a as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
      ],
      overrides: [
        for (final o in (json['overrides'] as List<dynamic>? ?? const []))
          PlanOverride.fromJson(
            (o as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
      ],
      unitsPerDay: unitsPerDay,
      // An unknown name falls back to `ignore` rather than throwing: a plan
      // written by a newer build, or a hand-edited file, should still schedule.
      // Nothing about the plan's *dates* changes, only how a missed day is read,
      // and the one that changes nothing is the safe answer.
      spillover: SpilloverMode.values.firstWhere(
        (m) => m.name == json['spillover'],
        orElse: () => SpilloverMode.ignore,
      ),
      items: [
        for (final i in (json['items'] as List<dynamic>? ?? const []))
          PlanItem.fromJson(
            (i as Map<dynamic, dynamic>).cast<String, dynamic>(),
          ),
      ],
      flowsToNextItem: json['flowsToNextItem'] == true,
      startDay: json['startDay'] == null
          ? null
          : Day.of(DateTime.parse(json['startDay'] as String)),
      // A plan written before pacing existed reads as "N a day", which is what
      // its own unitsPerDay always meant — so the fallback is the old
      // behaviour rather than a new default.
      pacing: json['pacing'] == null
          ? AmountPerDay(unitsPerDay)
          : PlanPacing.fromJson(
              (json['pacing'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
            ),
      review: json['review'] == null
          ? null
          : PlanReview.fromJson(
              (json['review'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
            ),
      weekdayAmounts: _weekdayAmountsFrom(json['weekdayAmounts']),
      dateAmounts: _dateAmountsFrom(json['dateAmounts']),
      dayTypeAmounts: _dayTypeAmountsFrom(json['dayTypeAmounts']),
    ).importedAmounts();
  }

  /// Fold the plan's old per-weekday / per-date / per-day-type amounts into each
  /// item's own `when` table, once, as the file is read.
  ///
  /// Two formats exist and only one is the plan's own. `R3` says a plan's
  /// amounts are rows, per item; `R17` says a one-day adjustment is a row that
  /// lasts one day. A file written before that carries the maps instead. This
  /// turns one into the other at the parse boundary, so every reader downstream
  /// sees exactly one shape — the object of the whole model — and an old backup
  /// still imports with the amounts it had.
  ///
  /// The amount is copied to **every** item, not divided among them: the old
  /// maps were plan-wide, so "3 on Tuesdays" meant every item of that plan asked
  /// 3 on a Tuesday. Copying preserves that; splitting would not.
  ///
  /// A zero is kept, never dropped. Under the old chain `0` was a real answer —
  /// "this plan asks nothing here" — and `R24` keeps `asksNothing` apart from
  /// `coversNothing`. Dropping it would quietly turn a day off into a day at the
  /// plan's ordinary rate.
  LearningPlan importedAmounts() {
    if (weekdayAmounts.isEmpty && dateAmounts.isEmpty && dayTypeAmounts.isEmpty) {
      return this;
    }
    final rows = <WhenRow>[
      for (final e in weekdayAmounts.entries)
        WhenRow(kind: WhenKind.weekday, amount: e.value, weekday: e.key),
      for (final e in dateAmounts.entries)
        WhenRow(kind: WhenKind.date, amount: e.value, date: e.key.midnight),
      for (final e in dayTypeAmounts.entries)
        WhenRow(kind: WhenKind.dayType, amount: e.value, dayType: e.key),
    ];
    return copyWithItems([
      for (final item in items)
        item.withWhen(
          WhenTable([
            // The plan's old chain was date, then weekday, then day type — the
            // same precedence `WhenTable` spells as specificity. The item's own
            // rows go last, so that among rows of equal specificity the item
            // still wins: a later row wins the tie.
            for (final row in rows)
              // Not already said by the item. A file written by this build
              // carries both the maps and the rows they were folded into, so
              // without this a second read would add a copy of every row.
              if (!item.when.rows.contains(row)) row,
            ...item.when.rows,
          ]),
        ),
    ]);
  }

  /// This plan, with a different item list. Everything else is carried over
  /// unchanged; the amount maps stay so that a write still round-trips a file
  /// that had them until the maps are deleted in step 4's last commit.
  LearningPlan copyWithItems(List<PlanItem> next) => LearningPlan(
    id: id,
    name: name,
    displayCalendar: displayCalendar,
    assignments: assignments,
    overrides: overrides,
    unitsPerDay: unitsPerDay,
    spillover: spillover,
    items: next,
    flowsToNextItem: flowsToNextItem,
    startDay: startDay,
    pacing: pacing,
    review: review,
    weekdayAmounts: weekdayAmounts,
    dateAmounts: dateAmounts,
    dayTypeAmounts: dayTypeAmounts,
  );

  /// Weekday keys are validated rather than coerced. A stored `0` or `8` would
  /// otherwise be a silently-unreachable override — a setting the user believes
  /// is in force and that never fires, which is the failure mode this whole
  /// feature is most able to produce.
  static Map<int, int> _weekdayAmountsFrom(Object? raw) {
    if (raw == null) return const {};
    final out = <int, int>{};
    for (final entry in (raw as Map<dynamic, dynamic>).entries) {
      final weekday = int.parse(entry.key as String);
      if (weekday < DateTime.monday || weekday > DateTime.sunday) {
        throw FormatException('weekday must be 1..7, got $weekday');
      }
      out[weekday] = _amount(entry.value, 'weekday amount');
    }
    return out;
  }

  static Map<Day, int> _dateAmountsFrom(Object? raw) {
    if (raw == null) return const {};
    final out = <Day, int>{};
    for (final entry in (raw as Map<dynamic, dynamic>).entries) {
      out[Day.of(DateTime.parse(entry.key as String))] = _amount(
        entry.value,
        'date amount',
      );
    }
    return out;
  }

  /// Kind ids are the user's own names, so they are carried through as written
  /// rather than validated against a list: a plan may name a kind before the
  /// profile has any day marked with it, and refusing to load that plan would
  /// turn "not yet marked" into "your plan is broken".
  static Map<String, int> _dayTypeAmountsFrom(Object? raw) {
    if (raw == null) return const {};
    final out = <String, int>{};
    for (final entry in (raw as Map<dynamic, dynamic>).entries) {
      final id = entry.key as String;
      if (id.isEmpty) throw const FormatException('a day type needs a name');
      out[id] = _amount(entry.value, 'day type amount');
    }
    return out;
  }

  static int _amount(Object? raw, String what) {
    final value = (raw as num).toInt();
    if (value < 0) throw FormatException('$what must not be negative');
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is LearningPlan &&
      other.id == id &&
      other.name == name &&
      other.displayCalendar == displayCalendar &&
      other.unitsPerDay == unitsPerDay &&
      other.spillover == spillover &&
      other.flowsToNextItem == flowsToNextItem &&
      other.startDay == startDay &&
      other.pacing == pacing &&
      other.review == review &&
      _sameItems(items, other.items) &&
      mapEquals(other.weekdayAmounts, weekdayAmounts) &&
      mapEquals(other.dateAmounts, dateAmounts) &&
      mapEquals(other.dayTypeAmounts, dayTypeAmounts) &&
      _sameAssignments(assignments, other.assignments) &&
      _sameOverrides(overrides, other.overrides);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    displayCalendar,
    unitsPerDay,
    spillover,
    startDay,
    pacing,
    review,
    Object.hashAllUnordered(
      weekdayAmounts.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      dateAmounts.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      dayTypeAmounts.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(assignments),
    Object.hashAll(overrides),
  );

  static bool _sameAssignments(List<PlanAssignment> a, List<PlanAssignment> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// A copy with the date amounts replaced, everything else carried across.
  ///
  /// The calendar edits one collection on a plan it did not construct, and
  /// rebuilding a plan from a handful of visible fields is how the rest of it
  /// gets dropped — the override maps, the item sequence, the rule.
  LearningPlan copyWithDateAmounts(Map<Day, int> amounts) => LearningPlan(
    id: id,
    name: name,
    assignments: assignments,
    overrides: overrides,
    displayCalendar: displayCalendar,
    unitsPerDay: unitsPerDay,
    weekdayAmounts: weekdayAmounts,
    dateAmounts: amounts,
    dayTypeAmounts: dayTypeAmounts,
    spillover: spillover,
    items: items,
    flowsToNextItem: flowsToNextItem,
    startDay: startDay,
    pacing: pacing,
    review: review,
  );

  static bool _sameItems(List<PlanItem> a, List<PlanItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameOverrides(List<PlanOverride> a, List<PlanOverride> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The planner's answers: which days a plan fires on, and what fires on a day.
///
/// Everything here is a derivation over the plan's own rules; the event log is
/// not touched. Days are generated on demand for the window asked — never
/// materialised years ahead, so a daf-yomi-sized plan costs nothing until a
/// visible window asks.
class PlannerSchedule {
  const PlannerSchedule._();

  /// The assignments of [plan] that fire on [info], in plan order.
  static List<PlanAssignment> assignmentsOn(LearningPlan plan, DayInfo info) {
    final movedFrom = {
      for (final o in plan.overrides)
        if (o.from == info.day) o.assignmentId,
    };
    final active = <PlanAssignment>[
      for (final a in plan.assignments)
        if (a.rule.matches(info) && !movedFrom.contains(a.id)) a,
    ];
    final present = {for (final a in active) a.id};
    return [
      ...active,
      for (final a in plan.assignments)
        if (plan.overrides.any(
              (o) => o.assignmentId == a.id && o.to == info.day,
            ) &&
            !present.contains(a.id))
          a,
    ];
  }

  /// Move one occurrence without changing the plan's rule.
  static LearningPlan move(
    LearningPlan plan, {
    required String assignmentId,
    required Day from,
    required Day to,
  }) => LearningPlan(
    id: plan.id,
    name: plan.name,
    assignments: plan.assignments,
    displayCalendar: plan.displayCalendar,
    overrides: [
      ...plan.overrides.where(
        (o) => o.assignmentId != assignmentId || o.from != from,
      ),
      PlanOverride(assignmentId: assignmentId, from: from, to: to),
    ],
  );

  /// Move every occurrence from [from] through [through] by [days].
  static LearningPlan shiftAfter(
    LearningPlan plan, {
    required Day from,
    required Day through,
    required int days,
    required DayInfo Function(Day) info,
  }) {
    if (days == 0) return plan;
    var next = plan;
    for (final day in daysOn(plan, info, from, through)) {
      for (final assignment in assignmentsOn(plan, info(day))) {
        next = move(
          next,
          assignmentId: assignment.id,
          from: day,
          to: day + days,
        );
      }
    }
    return next;
  }

  /// Every day in `from..to` inclusive on which any assignment of [plan]
  /// fires, ascending. A day with two firing assignments appears once.
  static Iterable<Day> daysOn(
    LearningPlan plan,
    DayInfo Function(Day) info,
    Day from,
    Day to,
  ) sync* {
    for (var d = from; d <= to; d = d + 1) {
      final day = info(d);
      if (plan.assignments.any((a) => a.rule.matches(day))) yield d;
    }
  }
}
