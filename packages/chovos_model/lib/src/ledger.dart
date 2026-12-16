import 'ask.dart';
import 'day.dart';
import 'kind.dart';
import 'log.dart';
import 'plan.dart';
import 'review.dart';

/// What a day's row says about one unit.
///
/// **Four states, and the third is new** (`R2`): a unit can be done on this day for this plan, done
/// for this plan on another day, **recorded here but not counted for this plan** — a manual mark the
/// plan cannot claim — or not done. The third is the one the day sheet must show, because otherwise
/// the strict rule looks like a bug from the user's side.
enum LedgerState { doneHere, doneElsewhere, recordedNotCounted, notDone }

class LedgerRow {
  const LedgerRow({
    required this.seferId,
    required this.unit,
    required this.state,
    this.occurrence = 0,
    this.passes = 0,
    this.passesOnDay = 0,
  });

  final String seferId;
  final int unit;
  final LedgerState state;

  /// Which pass of the unit this row is, when a wrapping range asks for it more than once (`R6`).
  final int occurrence;

  /// How many times this plan has ticked the unit, ever — **only while it still counts as
  /// learned**. A count is history, and history is real after an un-mark; but a unit the user has
  /// un-ticked is not owed work, so the ledger offers it as neither done nor outstanding. The raw
  /// count is what the row shows; the state is what it means.
  final int passes;

  /// How many of those ticks were **on the day being read**, which is what satisfies *this*
  /// occurrence of the row.
  final int passesOnDay;

  @override
  bool operator ==(Object other) =>
      other is LedgerRow &&
      other.seferId == seferId &&
      other.unit == unit &&
      other.state == state &&
      other.occurrence == occurrence &&
      other.passes == passes &&
      other.passesOnDay == passesOnDay;

  @override
  int get hashCode =>
      Object.hash(seferId, unit, state, occurrence, passes, passesOnDay);

  @override
  String toString() => '$seferId:$unit ${state.name}#$occurrence';
}

class ItemLedger {
  const ItemLedger({required this.itemId, required this.ask, required this.rows});

  final String itemId;
  final Ask ask;
  final List<LedgerRow> rows;
}

/// The day's ledger: what each item asks for, and the rows that answer it.
class DayLedger {
  const DayLedger(this.items);

  final List<ItemLedger> items;

  int get totalAsked => items.fold(
        0,
        (sum, i) => sum + (i.ask is AskCount ? (i.ask as AskCount).units : 0),
      );

  /// The first unit the day's ledger offers, for a caller that wants to know where the plan holds.
  int? get itemsFirstUnit {
    for (final item in items) {
      if (item.rows.isNotEmpty) return item.rows.first.unit;
    }
    return null;
  }

  int get totalDone => items.fold(
        0,
        (sum, i) => sum + i.rows.where((r) => r.state == LedgerState.doneHere).length,
      );

  static DayLedger build({
    required Plan plan,
    required Day day,
    required DayKinds kinds,
    required Log log,
    required SeferIndex sefers,
    required PlanIndex plans,
    CycleUnit? cycleUnit,
    Set<String> Function(String seferId)? requires,
  }) {
    final items = <ItemLedger>[];
    for (final item in plan.items) {
      final ask = askFor(
        plan: plan,
        item: item,
        day: day,
        kinds: kinds,
        log: log,
        sefers: sefers,
        plans: plans,
        cycleUnit: cycleUnit,
      );
      items.add(ItemLedger(
        itemId: item.id,
        ask: ask,
        rows: _rowsFor(
          plan: plan,
          item: item,
          day: day,
          ask: ask,
          kinds: kinds,
          log: log,
          sefers: sefers,
          cycleUnit: cycleUnit,
          requires: requires,
        ),
      ));
    }
    return DayLedger(items);
  }

  static List<LedgerRow> _rowsFor({
    required Plan plan,
    required Item item,
    required Day day,
    required Ask ask,
    required DayKinds kinds,
    required Log log,
    required SeferIndex sefers,
    CycleUnit? cycleUnit,
    Set<String> Function(String seferId)? requires,
  }) {
    final out = <LedgerRow>[];
    switch (item.scope) {
      case NodeScope scope:
        if (ask is! AskCount || ask.units <= 0) break;
        final sefer = sefers.require(scope.seferId);
        final end = scope.endUnit ?? sefer.unitCount;
        // The rows are **the day's list**, so they start where the plan stood when the day began:
        // yesterday's position. Ticking an item then shows it done in place instead of yanking the
        // list up by one under the user's finger, and a re-read of the day shows the same list.
        var unit = positionFor(
          plan: plan,
          scope: scope,
          log: log,
          asOf: day.addDays(-1),
        );
        // **A unit ticked today holds the list where it is** (`R9`). A unit that was ticked years
        // ago *and* today is behind the plan's position by yesterday's reading, and dropping its
        // row would make the tick the user just made disappear from the day they made it on — the
        // list may not shrink as the day is worked. So the position is the earlier of "where the
        // plan stood" and "the first unit whose newest mark is today".
        for (var u = scope.startUnit; u < unit; u++) {
          final last = log.lastLearningDayFor(plan.id, scope.seferId, u);
          if (last != null && last >= day) {
            unit = u;
            break;
          }
        }
        var taken = 0;
        var occurrence = 0;
        while (taken < ask.units) {
          if (unit > end) {
            if (!scope.wraps) break;
            unit = scope.startUnit;
            occurrence++;
          }
          out.add(
            _row(
              plan,
              scope.seferId,
              unit,
              day,
              log,
              occurrence: occurrence,
              requires: requires,
            ),
          );
          unit++;
          taken++;
        }
      case ReviewScope scope:
        // **A review's rows do not ask the plan's amount** (`R21`): its ask *is* the set the log
        // says is due, so the rows are read from the log whether or not the plan's own rate says
        // anything. Guarding on the ask made a review ticked today vanish from the day's list —
        // the very thing `R9` forbids — because the tick had already taken the unit out of the
        // due set, so the ask was zero.
        //
        // **The step's own rows still decide whether it runs at all** (`R3`): a review that rests
        // on a kind of day, or on a date, says so in its own table, and a step whose rows say
        // nothing about this day runs on none of it.
        if (!plan.rowsFor(item.id).any(
              (row) =>
                  row.inForceOn(day) &&
                  row.matches(day, kinds.of(day)) &&
                  row.amount == null,
            )) {
          break;
        }
        final due = reviewDue(
          ofPlanId: scope.ofPlanId,
          log: log,
          day: day,
          windows: scope.windows,
        );
        final seen = <UnitRef>{};
        for (final ref in due) {
          out.add(_row(plan, ref.$1, ref.$2, day, log, requires: requires));
          seen.add(ref);
        }
        // **A review ticked today stays on the list** (`R9`). The due set is what was owed this
        // morning, so today's own pass has already taken the unit out of it — and a day's list
        // that shrinks as you work is the one thing `R9` forbids. The add-back is exactly "this
        // plan ticked it today", never "this unit changed today", so a fresh learn of something
        // that was not due cannot slip in: it would have to have been in the due set already.
        for (final mark in log.forPlan(scope.ofPlanId)) {
          // **A `done` mark keeps its row; a `reviewed` one does not need to.** A chazara recorded
          // from the unit's own screen restarts the plan's clock, so the unit leaves the due set,
          // and the day sheet does not ask for it a second time — that is the whole difference
          // between "tick the row" and "record a pass", and re-adding it would erase it.
          if (mark.day != day || mark.kind != MarkKind.done) continue;
          final ref = (mark.seferId, mark.unit);
          if (!seen.add(ref)) continue;
          out.add(_row(plan, ref.$1, ref.$2, day, log, requires: requires));
        }
      case CycleScope scope:
        final unit = cycleUnit?.call(scope.cycleId, day);
        if (unit != null) {
          out.add(_row(plan, scope.seferId, unit, day, log, requires: requires));
        }
    }
    return out;
  }

  static LedgerRow _row(
    Plan plan,
    String seferId,
    int unit,
    Day day,
    Log log, {
    int occurrence = 0,
    Set<String> Function(String seferId)? requires,
  }) {
    final learned = _learned(log, seferId, unit, requires);
    final passes = learned ? log.passesFor(plan.id, seferId, unit) : 0;
    final passesOnDay = learned ? log.passesOnFor(plan.id, seferId, unit, day) : 0;
    final passesBefore = learned
        ? log.passesBeforeFor(plan.id, seferId, unit, day)
        : 0;
    return LedgerRow(
      seferId: seferId,
      unit: unit,
      state: _stateOf(
        learned: learned,
        passes: passes,
        passesOnDay: passesOnDay,
        passesBefore: passesBefore,
        occurrence: occurrence,
      ),
      occurrence: occurrence,
      passes: passes,
      passesOnDay: passesOnDay,
    );
  }

  /// Whether the unit counts as learned **now**, by the layers the caller says it needs.
  ///
  /// Supplied rather than assumed (`R15`'s shape, and `standingFor`'s): the app has a per-sefer
  /// required set and the package has no opinion about mefarshim.
  static bool _learned(
    Log log,
    String seferId,
    int unit,
    Set<String> Function(String seferId)? requires,
  ) {
    final needed = requires?.call(seferId) ?? const {mainLayerId};
    if (needed.isEmpty) return log.isDone(seferId, unit);
    final have = log.completedLayers(seferId, unit);
    return needed.every(have.contains);
  }

  /// What one row says, from the two counts.
  ///
  /// **Per occurrence, not per unit.** A plan that asks for a unit three times has three rows
  /// for it, and the second is satisfied by a second tick on this day — a unit that is "done"
  /// once would otherwise satisfy all three, which is the bug `#50` fixed in the app and this
  /// package had written again.
  static LedgerState _stateOf({
    required bool learned,
    required int passes,
    required int passesOnDay,
    required int passesBefore,
    required int occurrence,
  }) {
    // **A unit nobody has learned is owed, whichever plan is asking.** Not "recorded elsewhere":
    // that state is about work that exists and cannot be counted, and an un-learned unit has no
    // work at all.
    if (!learned) return LedgerState.notDone;
    if (passes == 0) {
      // Not this plan's at all — offered, never hidden, because the work is on the page and the
      // plan cannot count it (`R2`). The one tap beside the row is what adopts it.
      return LedgerState.recordedNotCounted;
    }
    if (passesOnDay > occurrence) return LedgerState.doneHere;
    // **Earlier days only.** A tick dated after the day being read has not happened yet, and
    // counting it would let a past sheet show work that came later.
    if (passesBefore > occurrence) return LedgerState.doneElsewhere;
    return LedgerState.notDone;
  }
}
