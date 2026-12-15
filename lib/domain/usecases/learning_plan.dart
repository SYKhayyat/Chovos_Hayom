import 'package:chovos_hayom/core/day.dart';

import 'item_when.dart';
import 'recurrence.dart';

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
    this.finishBy,
    this.until,
    this.reviewOf,
    this.windows = const [],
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

  /// **This step's own target** (`R22`): the day it must be done by, or null when
  /// the step has no target of its own and the plan's is the one that applies.
  ///
  /// A date, not a rate, because the date is what a person actually fixes — "Yoma
  /// by Chanuka" — and the rate is then arithmetic the app can do rather than a
  /// second number the user has to keep consistent with the first. It is a
  /// **check** (`R8`), never a source of amounts: nothing distributes work to make
  /// this date; the plan's rows keep asking what they ask, and this says whether
  /// the step is on pace for it.
  ///
  /// Null is not "no deadline in a general sense" — it is *this step does not
  /// speak for itself*, which is the normal case: a plan of four sefarim working
  /// through them one after another usually has one target for the chain, and
  /// only a step with its own appointment ("finish Yoma before the siyum") needs
  /// one here.
  final Day? finishBy;

  /// **This step's own boundary** (`R25`): `'perek'` means this sefer's amount is
  /// "the rest of the perek I am in", and null means *this step does not speak for
  /// itself* — the plan's own [LearningPlan.until] is then the one that applies, or
  /// nothing is, and the step asks a count.
  ///
  /// **A row beats the plan, because a row is the more specific statement** (`R3`).
  /// That is what lets one sefer in a chain finish its perakim while the sefarim
  /// beside it keep an ordinary rate: the boundary is a fact about *that* sefer's
  /// pagination, and a plan-wide flag cannot say it about one step and not another.
  final String? until;

  /// **The plan whose own work this step reviews** (`R20`), or null for a step
  /// that works through a sefer.
  ///
  /// A review step is not a range: what it covers is *derived* — the units of
  /// [reviewOf] whose most recent mark is old enough, recomputed from the log
  /// every day (`ReviewDue`). That is why it carries no `amount` and no
  /// `startUnit`: a number here would be a schedule, which is exactly what `R20`
  /// says spaced repetition is not.
  ///
  /// Usually the plan's own id. Naming another plan is allowed and is not a
  /// special case — a review reads **marks, never asks** (`R5`), so two plans
  /// cannot review each other into a loop.
  final String? reviewOf;

  /// The window sizes a review step asks for, in days (`R20`): `[7, 30]` means
  /// "anything whose last mark in [reviewOf] is at least a week old, and anything
  /// at least a month old". A minimum age, never a band — a review you skipped is
  /// still owed tomorrow — and the windows union, so a unit 200 days old is one
  /// unit and not two.
  ///
  /// Empty on a review step is "has not said how old old is", which asks
  /// nothing. Empty on a node step is the only legal value.
  final List<int> windows;

  /// Whether this step reviews rather than works through a sefer.
  bool get isReview => reviewOf != null;

  /// A step that reviews [ofPlanId]'s old work instead of working through a
  /// sefer.
  ///
  /// [nodeId] is empty on purpose: a review covers units of many sefers, so there
  /// is no single node to name, and an empty id resolves to no range in
  /// `PlanRange.resolve` — which is the right contribution, because a review step
  /// does not extend what the plan covers.
  PlanItem.review({
    required this.id,
    required String ofPlanId,
    required List<int> windows,
    this.label,
    this.when = WhenTable.empty,
    this.finishBy,
  }) : nodeId = '',
       until = null,
       startUnit = null,
       endUnit = null,
       wrapsRange = false,
       reviewOf = ofPlanId,
       windows = List.unmodifiable(windows);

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
    finishBy: finishBy,
    until: until,
    reviewOf: reviewOf,
    windows: windows,
  );

  /// This item with different review windows.
  ///
  /// A review step's windows are the whole of its schedule, so editing them is
  /// the edit a review step has — there is no range and no amount to change.
  PlanItem withWindows(List<int> days) => PlanItem(
    id: id,
    nodeId: nodeId,
    label: label,
    startUnit: startUnit,
    endUnit: endUnit,
    wrapsRange: wrapsRange,
    when: when,
    finishBy: finishBy,
    until: until,
    reviewOf: reviewOf,
    windows: List.unmodifiable(days),
  );

  /// This item with a target, or with none when [day] is null.
  ///
  /// The null case is a real edit — "this step does not have its own deadline
  /// after all" — and it is why the parameter is nullable rather than the method
  /// being `withFinishBy` alone.
  PlanItem withFinishBy(Day? day) => PlanItem(
    id: id,
    nodeId: nodeId,
    label: label,
    startUnit: startUnit,
    endUnit: endUnit,
    wrapsRange: wrapsRange,
    when: when,
    finishBy: day,
    until: until,
    reviewOf: reviewOf,
    windows: windows,
  );

  /// This step asking [amount] on [day], as **one appended row** — the item's copy of
  /// [LearningPlan.withDateAmount], and for the same reason: `+` on a day is a
  /// correction written after what the step used to say, not a rewrite of its table.
  PlanItem withDateAmount(Day day, int amount) => withWhen(
    WhenTable([
      ...when.rows,
      WhenRow(
        kind: WhenKind.date,
        amount: amount < 0 ? 0 : amount,
        date: day.midnight,
      ),
    ]),
  );

  /// This step with a boundary, or with none when [boundary] is null.
  ///
  /// The null case is a real edit — "this sefer is an ordinary rate after all" —
  /// and the same reason [withFinishBy] takes a nullable day.
  PlanItem withUntil(String? boundary) => PlanItem(
    id: id,
    nodeId: nodeId,
    label: label,
    startUnit: startUnit,
    endUnit: endUnit,
    wrapsRange: wrapsRange,
    when: when,
    finishBy: finishBy,
    until: boundary,
    reviewOf: reviewOf,
    windows: windows,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'nodeId': nodeId,
    if (label != null) 'label': label,
    if (startUnit != null) 'startUnit': startUnit,
    if (endUnit != null) 'endUnit': endUnit,
    if (wrapsRange) 'wrapsRange': true,
    if (when.rows.isNotEmpty) 'when': when.toJson(),
    // Written as a plain day ordinal, like every other date in the file, so a
    // file does not have to be read through a timezone to be understood.
    if (finishBy != null) 'finishBy': finishBy!.ordinal,
    // Written only when the step speaks for itself, so a file of ordinary steps is
    // the file it always was and an old backup reads unchanged.
    if (until != null) 'until': until,
    // A review step's two facts, written only when it is one, so a file of node
    // steps is the file it always was.
    if (reviewOf != null) 'reviewOf': reviewOf,
    if (windows.isNotEmpty) 'windows': windows,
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
      finishBy: _day(json['finishBy']),
      until: json['until'] as String?,
      reviewOf: json['reviewOf'] as String?,
      windows: _windows(json['windows']),
    );
  }

  /// Window sizes off a file: positive whole days, or empty.
  ///
  /// **A zero or negative window is refused** rather than clamped. It is a stored
  /// setting that reads as in force and is not — a window of 0 would make every
  /// unit ever touched due forever, which looks like a working review and is a
  /// permanent backlog.
  static List<int> _windows(Object? raw) {
    if (raw == null) return const [];
    final out = <int>[
      for (final w in raw as List) (w as num).toInt(),
    ];
    for (final w in out) {
      if (w <= 0) {
        throw const FormatException('a review window must be a day or more');
      }
    }
    return List.unmodifiable(out);
  }

  /// A stored day, refused when it is not one.
  ///
  /// A negative ordinal is not a date; letting it through would put a target
  /// somewhere before 1970 and make every projection about it nonsense.
  static Day? _day(Object? raw) {
    if (raw == null) return null;
    final value = (raw as num).toInt();
    if (value < 0) throw const FormatException('finishBy must not be negative');
    return Day(value);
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
      other.wrapsRange == wrapsRange &&
      // `when` and `finishBy` are part of the item's identity: two steps that
      // differ only in when they ask, or in the date they must land by, are
      // different steps, and leaving them out of `==` makes an edit invisible to
      // every comparison that decides whether to rebuild or resave.
      other.when == when &&
      other.finishBy == finishBy &&
      other.until == until &&
      other.reviewOf == reviewOf &&
      // Element-wise: a `List` compares by identity, and two steps that differ
      // only in their windows are different steps.
      _sameWindows(other.windows, windows);

  @override
  int get hashCode => Object.hash(
    id,
    nodeId,
    label,
    startUnit,
    endUnit,
    wrapsRange,
    when,
    finishBy,
    until,
    reviewOf,
    Object.hashAll(windows),
  );

  static bool _sameWindows(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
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
    this.until,
    this.when = WhenTable.empty,
    this.spillover = SpilloverMode.ignore,
    this.items = const [],
    this.flowsToNextItem = false,
    this.startDay,
    this.pacing = const AmountPerDay(1),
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

  /// The **boundary** the plan's base amount means, or null for "no boundary"
  /// (`R25`).
  ///
  /// `'perek'` says the day's ask is *the rest of the perek the learner is in*,
  /// which is a number that changes every day and that no field could hold. It is
  /// resolved where the log is in hand — [PlanAsk] — so this file stays a
  /// description of the plan and not a cache of an answer.
  ///
  /// **A narrower row still wins.** "Five on Fridays, the rest of the perek
  /// otherwise" is a sentence the table already speaks (`R3`), and the boundary is
  /// the *base* whose place in that order this preserves.
  ///
  /// **[unitsPerDay] is not dead when this is set.** It is the number every reader
  /// without a log has — the calendar cell, the pacing check, the target date —
  /// and the honest name for it there is "the plan's stated rate", which for a
  /// boundary plan is what the user expects on an ordinary day. It is also the
  /// fallback when the sefer has no perek map (five sefers have none, `F2`): a
  /// boundary that cannot be read leaves the plan asking its rate rather than
  /// nothing.
  final String? until;

  /// What this plan asks for on a day nothing narrower covers, as **one table of
  /// rows** (`R3`): a named date, a range, a weekday, or a kind of day.
  ///
  /// **This replaces three parallel maps** — weekday, date, kind — and the
  /// replacement is the point of the redesign. Three maps were three answers to
  /// one question, resolved by a chain that lived in each reader, so the
  /// precedence `date > weekday > kind > base` was true only for readers that
  /// bothered to spell it out. One table, with the precedence written down once
  /// in [WhenTable], is what makes the calendar, the day sheet and the projection
  /// agree by construction.
  ///
  /// **An amount of `0` is legal and means "nothing here"** — a day off, a rest,
  /// a fast. Rows rather than a denser whole-day map are what keep "asks for
  /// nothing" and "says nothing" tellable apart (`R24`).
  ///
  /// Empty is "has not said", not "asks nothing": a plan that has said nothing
  /// asks [unitsPerDay]. The two must not be collapsed, or a plan that sleeps and
  /// a plan that is broken look the same.
  final WhenTable when;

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
    // Omitted when null, which is every plan that states a count.
    if (until != null) 'until': until,
    'spillover': spillover.name,
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
    'flowsToNextItem': flowsToNextItem,
    // Omitted when null, which is "today". See [startDay].
    if (startDay != null) 'startDay': startDay.toString(),
    'pacing': pacing.toJson(),
    // One key, one shape. A pre-table file's three maps are read by [_whenFrom]
    // and written back as rows; nothing is written that a later reader would
    // have to special-case.
    if (when.rows.isNotEmpty) 'when': when.toJson(),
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
      // A boundary this build does not know is read as none, the same way an
      // unknown spillover reads as `ignore`: the plan still schedules, it just
      // asks its stated rate instead of a boundary it cannot compute. Reading it
      // as an error would refuse a whole file over one newer field.
      until: json['until'] is String ? json['until'] as String : null,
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
        // An old file's review block becomes a review step. `R20` says a review
        // is a scope the user writes, so the schedule it used to be has to land
        // somewhere — and the only honest landing place is an item.
        ?_reviewItem(json),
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
      when: _whenFrom(json),
    );
  }

  /// An old file's `review` block, as a review step, or null when it has none.
  ///
  /// `PlanReview` was a **schedule** — a date, a weekday, or "every *n* days" —
  /// and `R20` replaced that with a *scope*: windows of minimum age on a step.
  /// The block is read here and written back as a step, so a file imports into
  /// the one shape and never has to be special-cased again.
  ///
  /// The mapping is exact for two of the three forms and deliberately lossy for
  /// the third:
  ///
  /// * `onWeekday` → a weekday row. The same statement.
  /// * `onDate` → a date row. Likewise.
  /// * `everyDays` → **no rows**, and the difference is the point of the change:
  ///   a period is a schedule ("ask on every seventh day") and a window is a
  ///   minimum age ("ask until it is a week old"), and a scope asks every day.
  ///   The work asked for is unchanged; the number of days it is asked on goes
  ///   up. `R20` chose that on purpose — a review you skipped is still owed
  ///   tomorrow — and rebuilding a `from`-anchored row set would have been a
  ///   schedule wearing a table's clothes.
  static PlanItem? _reviewItem(Map<String, dynamic> json) {
    final review = json['review'];
    if (review == null) return null;
    final block = (review as Map<dynamic, dynamic>).cast<String, dynamic>();
    final window = (block['windowDays'] as num?)?.toInt() ?? 7;
    // A window of zero would make every unit ever touched due forever, which
    // reads as a working review and is a permanent backlog. `PlanItem._windows`
    // refuses it too; refusing here keeps the refusal at the boundary where the
    // bad number came from.
    if (window < 1) return null;
    final when = (block['when'] as Map<dynamic, dynamic>?)?.cast<String, dynamic>();
    final rows = <WhenRow>[];
    switch (when?['kind']) {
      case 'onWeekday':
        final weekday = (when?['weekday'] as num?)?.toInt();
        if (weekday != null &&
            weekday >= DateTime.monday &&
            weekday <= DateTime.sunday) {
          rows.add(WhenRow(kind: WhenKind.weekday, amount: 1, weekday: weekday));
        }
      case 'onDate':
        final date = when?['day'];
        if (date is String) {
          rows.add(
            WhenRow(
              kind: WhenKind.date,
              amount: 1,
              date: DateTime.parse(date),
            ),
          );
        }
    }
    return PlanItem.review(
      // Deterministic, so importing the same file twice cannot produce two
      // steps with different ids and a plan that reviews itself twice.
      id: 'review-${json['id'] ?? ''}-$window',
      ofPlanId: (json['id'] as String?) ?? '',
      windows: [window],
      when: WhenTable(rows),
    );
  }

  /// The plan's own table, from the file — in either shape it can arrive in.
  ///
  /// `R3` says amounts are rows. A file written before that carries three maps: a
  /// weekday map, a date map and a kind-of-day map, resolved by a chain of `??` in
  /// every reader. They are read here and turned into rows in that same
  /// precedence, so an old backup imports with the amounts it had, and no reader
  /// downstream ever sees the second shape.
  ///
  /// A zero is kept: under the old chain `0` was a real answer — "asks nothing
  /// here" — and dropping it would turn a day off into a day at the base rate.
  ///
  /// The maps' rows come **first**, so among rows of equal specificity the later
  /// one wins and an item's own rows (which [PlanItem.when] puts after this
  /// table) still beat what the plan itself said.
  static WhenTable _whenFrom(Map<String, dynamic> json) {
    final rows = <WhenRow>[
      for (final e in _weekdaysFrom(json['weekdayAmounts']).entries)
        WhenRow(kind: WhenKind.weekday, amount: e.value, weekday: e.key),
      for (final e in _datesFrom(json['dateAmounts']).entries)
        WhenRow(kind: WhenKind.date, amount: e.value, date: e.key.midnight),
      for (final e in _kindsFrom(json['dayTypeAmounts']).entries)
        WhenRow(kind: WhenKind.dayType, amount: e.value, dayType: e.key),
    ];
    return WhenTable([...rows, ...WhenTable.fromJson(json['when']).rows]);
  }

  /// This plan, with a different amount table.
  LearningPlan withWhen(WhenTable table) => copyWithItems(items, when: table);

  /// This plan asking [amount] for [day], as **one appended row** (`R17`) —
  /// never a rewritten table.
  ///
  /// Appending is what makes the edit readable in the file and the undo free: the
  /// row that said "two a day" is still there, and the row that says "three on
  /// the 4th" comes after it.
  LearningPlan withDateAmount(Day day, int amount) => withWhen(
    WhenTable([
      ...when.rows,
      WhenRow(
        kind: WhenKind.date,
        amount: amount < 0 ? 0 : amount,
        date: day.midnight,
      ),
    ]),
  );

  /// This plan with [amounts] as its answer for exactly those days, replacing
  /// whatever each of them said before.
  ///
  /// The difference from [withDateAmount] is the difference between an edit and a
  /// re-plan: `+` on Thursday appends a correction and keeps the history readable,
  /// while a recompute has just decided the whole window and must not leave the
  /// rows it is replacing standing behind it. Rows about other days, and every
  /// non-date row, are untouched — a weekday rule is not what a recompute moved.
  LearningPlan withDates(Map<Day, int> amounts) {
    if (amounts.isEmpty) return this;
    final days = amounts.keys.toSet();
    return withWhen(
      WhenTable([
        for (final row in when.rows)
          if (!(row.kind == WhenKind.date &&
              row.date != null &&
              days.contains(Day.of(row.date!))))
            row,
        for (final day in (days.toList()..sort()))
          WhenRow(
            kind: WhenKind.date,
            amount: amounts[day]! < 0 ? 0 : amounts[day]!,
            date: day.midnight,
          ),
      ]),
    );
  }

  /// True when this plan has said something about [day] itself — a date row, as
  /// opposed to a weekday or kind rule that happens to cover it.
  ///
  /// The question the day sheet asks before offering "clear this plan from the
  /// day": there is nothing to clear where no date row was written, and a button
  /// that would do nothing is worse than no button.
  bool hasDate(Day day) =>
      when.rows.any((r) => r.kind == WhenKind.date && r.date == day.midnight);

  /// This plan with **no answer at all** for [day] — every date row for it gone.
  ///
  /// Distinct from a row of `0`, and the difference is the point: a zero says the
  /// plan was on that day and asked for nothing, while removing the row says it
  /// had nothing to say there. See [PlanEdit.removePlanFromDay].
  LearningPlan withoutDate(Day day) => withWhen(
    WhenTable([
      for (final row in when.rows)
        if (!(row.kind == WhenKind.date && row.date == day.midnight)) row,
    ]),
  );

  LearningPlan copyWithItems(List<PlanItem> next, {WhenTable? when}) =>
      LearningPlan(
        id: id,
        name: name,
        displayCalendar: displayCalendar,
        assignments: assignments,
        overrides: overrides,
        unitsPerDay: unitsPerDay,
        until: until,
        spillover: spillover,
        items: next,
        flowsToNextItem: flowsToNextItem,
        startDay: startDay,
        pacing: pacing,
        when: when ?? this.when,
      );

  /// Weekday keys are validated rather than coerced. A stored `0` or `8` would
  /// otherwise be a silently-unreachable override — a setting the user believes
  /// is in force and that never fires, which is the failure mode this whole
  /// feature is most able to produce.
  static Map<int, int> _weekdaysFrom(Object? raw) {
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

  static Map<Day, int> _datesFrom(Object? raw) {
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
  static Map<String, int> _kindsFrom(Object? raw) {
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
      other.until == until &&
      other.spillover == spillover &&
      other.flowsToNextItem == flowsToNextItem &&
      other.startDay == startDay &&
      other.pacing == pacing &&
      _sameItems(items, other.items) &&
      other.when == when &&
      _sameAssignments(assignments, other.assignments) &&
      _sameOverrides(overrides, other.overrides);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    displayCalendar,
    unitsPerDay,
    until,
    spillover,
    startDay,
    pacing,
    when,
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
