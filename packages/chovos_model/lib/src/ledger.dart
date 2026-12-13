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
  });

  final String seferId;
  final int unit;
  final LedgerState state;

  /// Which pass of the unit this row is, when a wrapping range asks for it more than once (`R6`).
  final int occurrence;

  @override
  bool operator ==(Object other) =>
      other is LedgerRow &&
      other.seferId == seferId &&
      other.unit == unit &&
      other.state == state &&
      other.occurrence == occurrence;

  @override
  int get hashCode => Object.hash(seferId, unit, state, occurrence);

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
        var taken = 0;
        var occurrence = 0;
        while (taken < ask.units) {
          if (unit > end) {
            if (!scope.wraps) break;
            unit = scope.startUnit;
            occurrence++;
          }
          out.add(_row(plan, scope.seferId, unit, day, log, occurrence));
          unit++;
          taken++;
        }
      case ReviewScope scope:
        if (ask is! AskCount || ask.units <= 0) break;
        final due = reviewDue(
          ofPlanId: scope.ofPlanId,
          log: log,
          day: day,
          windows: scope.windows,
        );
        for (final ref in due) {
          out.add(_row(plan, ref.$1, ref.$2, day, log));
        }
      case CycleScope scope:
        final unit = cycleUnit?.call(scope.cycleId, day);
        if (unit != null) out.add(_row(plan, scope.seferId, unit, day, log));
    }
    return out;
  }

  static LedgerRow _row(
    Plan plan,
    String seferId,
    int unit,
    Day day,
    Log log, [
    int occurrence = 0,
  ]) {
    final state = _stateOf(plan, seferId, unit, day, log);
    return LedgerRow(
      seferId: seferId,
      unit: unit,
      state: state,
      occurrence: occurrence,
    );
  }

  static LedgerState _stateOf(Plan plan, String seferId, int unit, Day day, Log log) {
    if (log.doneOnFor(plan.id, seferId, unit, day)) return LedgerState.doneHere;
    if (log.doneElsewhereFor(plan.id, seferId, unit, day)) {
      return LedgerState.doneElsewhere;
    }
    if (log.recordedOn(seferId, unit, day)) return LedgerState.recordedNotCounted;
    return LedgerState.notDone;
  }
}
