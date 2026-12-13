import 'ask.dart';
import 'day.dart';
import 'kind.dart';
import 'ledger.dart';
import 'log.dart';
import 'plan.dart';

/// One ask on one day of a preview.
class PreviewAsk {
  const PreviewAsk({required this.itemId, required this.ask});
  final String itemId;
  final Ask ask;
}

class PreviewDay {
  const PreviewDay({
    required this.day,
    required this.total,
    required this.asks,
    required this.exact,
  });

  final Day day;
  final int total;
  final List<PreviewAsk> asks;

  /// **Exact** when every ask this day came from rows and day kinds — the schedule, not a guess.
  /// **Projected** when a review item contributed (its set depends on marks not yet made) or when
  /// spillover is anything but `ignore` (the arithmetic needs shortfalls not yet known).
  ///
  /// A `FinishBy` target does **not** make the schedule a projection, because it never changes an ask
  /// (`R8`) — only the comparison line under it.
  final bool exact;
}

/// What a plan asks for on the days ahead.
///
/// **The horizon is derived, not chosen** (`R12`): to the plan's own end when it has one; at least far
/// enough for every row to have fired once (a date row eight months out must be visible, or the user
/// cannot check what they wrote); and never more than [cap] days of screen.
class Preview {
  const Preview(this.days, {this.truncated = false});

  final List<PreviewDay> days;

  /// True when the horizon was cut by `cap` before the plan ended — the screen must say so rather
  /// than let a long plan look short.
  final bool truncated;

  bool get allExact => days.every((d) => d.exact);

  /// Days with something asked. A rule table's preview is mostly rest days.
  Iterable<PreviewDay> get asking => days.where((d) => d.total > 0);
}

Preview preview({
  required Plan plan,
  required Day from,
  required Log log,
  required DayKinds kinds,
  required SeferIndex sefers,
  required PlanIndex plans,
  CycleUnit? cycleUnit,
  int cap = 400,
}) {
  var end = from.addDays(29);
  void raise(Day d) {
    if (d > end) end = d;
  }

  final own = plan.pacing;
  if (own is FinishBy) raise(own.day);
  for (final item in plan.items) {
    final p = item.pacing;
    if (p is FinishBy) raise(p.day);
    for (final row in plan.rowsFor(item.id)) {
      final to = row.to;
      if (to != null) raise(to);
      final when = row.when;
      if (when is OnDate) raise(when.day);
    }
  }

  // A catch-up or slide plan accumulates what is not done, so a preview that assumed nothing is ever
  // done would spiral: 2, 4, 6, 8 … and the user would read that as the app being wrong. The preview
  // answers "if you keep up", which is the only question a schedule can answer about the future.
  final extra = <Mark>[];
  var logSoFar = log;
  var nextExtra = log.marks.fold(0, (top, m) => m.seq > top ? m.seq : top) + 1;

  final days = <PreviewDay>[];
  var day = from;
  var count = 0;
  while (day <= end && count < cap) {
    final asks = <PreviewAsk>[];
    var total = 0;
    var exact = plan.spillover == Spillover.ignore;
    for (final item in plan.items) {
      final ask = askFor(
        plan: plan,
        item: item,
        day: day,
        kinds: kinds,
        log: logSoFar,
        sefers: sefers,
        plans: plans,
        cycleUnit: cycleUnit,
      );
      asks.add(PreviewAsk(itemId: item.id, ask: ask));
      if (ask is AskCount) {
        total += ask.units;
        if (ask.units > 0 && item.scope is ReviewScope) exact = false;
      }
    }
    days.add(PreviewDay(day: day, total: total, asks: asks, exact: exact));
    if (plan.spillover != Spillover.ignore) {
      final ledger = DayLedger.build(
        plan: plan,
        day: day,
        kinds: kinds,
        log: logSoFar,
        sefers: sefers,
        plans: plans,
        cycleUnit: cycleUnit,
      );
      for (final item in ledger.items) {
        for (final row in item.rows) {
          // Everything asked today is assumed done, including a unit the grid already recorded but
          // this plan did not count — keeping up means the one-tap reconcile happened (R2).
          if (row.state == LedgerState.doneHere) continue;
          extra.add(
            Mark(
              id: 'projected-$nextExtra',
              seq: nextExtra,
              seferId: row.seferId,
              unit: row.unit,
              day: day,
              kind: MarkKind.done,
              planId: plan.id,
            ),
          );
          nextExtra++;
        }
      }
      logSoFar = Log([...log.marks, ...extra]);
    }
    day = day.addDays(1);
    count++;
  }
  return Preview(days, truncated: day <= end);
}
