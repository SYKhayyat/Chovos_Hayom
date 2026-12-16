import 'day.dart';
import 'kind.dart';
import 'log.dart';
import 'plan.dart';
import 'review.dart';

/// What a plan asks for on a day.
///
/// `AskNone` is **not** the same as an ask of zero (`R4`): zero means "scheduled, and nothing is
/// wanted" (a deliberate day off); none means "not scheduled". Both show an empty day sheet, but only
/// the first is a rest day that spillover must step over.
sealed class Ask {
  const Ask();
}

class AskCount extends Ask {
  const AskCount(this.units, {this.byRow, this.addedBy = const []});

  final int units;

  /// The `set` row that decided it, when one did. The preview and the day sheet name it: one more
  /// indirection is one more way for a number to look arbitrary (`S18`).
  final String? byRow;
  final List<String> addedBy;

  @override
  bool operator ==(Object other) =>
      other is AskCount && other.units == units && other.byRow == byRow;

  @override
  int get hashCode => Object.hash(units, byRow);

  @override
  String toString() => 'ask $units${byRow == null ? '' : ' ($byRow)'}';
}

class AskNone extends Ask {
  const AskNone(this.reason);
  final String reason;

  @override
  bool operator ==(Object other) => other is AskNone && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'asks nothing ($reason)';
}

/// Resolves a cycle's unit for a day. The calendar or the cycle's own definition supplies this; the
/// model refuses to pretend it knows which daf it is.
typedef CycleUnit = int Function(String cycleId, Day day);

/// What does [item] ask for on [day]?
Ask askFor({
  required Plan plan,
  required Item item,
  required Day day,
  required DayKinds kinds,
  required Log log,
  required SeferIndex sefers,
  required PlanIndex plans,
  CycleUnit? cycleUnit,
  HebrewDate? hebrewDate,
  bool withSpillover = true,
}) {
  final scope = item.scope;

  if (scope is ReviewScope) {
    // The item's rows decide **which days** it runs (R5); the amount is the set that is due (R21).
    Row? runner;
    for (final row in plan.rowsFor(item.id)) {
      if (!row.inForceOn(day) || !row.matches(day, kinds.of(day), hebrewDate: hebrewDate)) continue;
      runner = row;
      break;
    }
    if (runner == null) return const AskNone('not scheduled');
    final due = reviewDue(
      ofPlanId: scope.ofPlanId,
      log: log,
      day: day,
      windows: scope.windows,
    );
    return AskCount(due.length, byRow: runner.id);
  }

  if (scope is CycleScope) {
    // The amount is in rows, but the *unit* comes from the cycle. Without it there is no row anyone
    // could tick, so the day asks nothing rather than showing a number the ledger cannot place.
    if (cycleUnit == null) return const AskNone('cycle unit not supplied');
    for (final row in plan.rowsFor(item.id)) {
      if (!row.inForceOn(day) || !row.matches(day, kinds.of(day), hebrewDate: hebrewDate)) continue;
      final amount = row.amount;
      if (amount is CountAmount) return AskCount(amount.units, byRow: row.id);
    }
    return const AskNone('cycle has no ask today');
  }

  if (!_isCurrent(plan: plan, item: item, log: log, sefers: sefers, day: day)) {
    // A chain is an order, not a set: an item does not ask until the one before it is finished.
    return const AskNone('waiting for an earlier item');
  }

  final node = scope as NodeScope;

  // **A scope already finished asks nothing.** Without this a plan that has learned its last daf
  // keeps asking for its rate: the position has nowhere left to point, so it falls back to the
  // scope's start and the clamp hands back a whole day's worth of work that does not exist. A
  // ledger offering ticks for a finished sefer is the visible symptom; the calendar counting it as
  // owing is the one that matters.
  //
  // Read **before today**, for the same reason the clamp below reads it that way (`R9`): a plan's
  // ask must not shrink under the user's finger, and ticking the last unit of the day must not make
  // today's own row disappear.
  if (!node.wraps &&
      log.firstUndoneFor(
            plan.id,
            node.seferId,
            node.startUnit,
            node.endUnit ?? sefers.require(node.seferId).unitCount,
            asOf: day.addDays(-1),
          ) ==
          null) {
    return const AskNone('scope finished');
  }

  final inForce = <Row>[];
  for (final row in plan.rowsFor(item.id)) {
    if (!row.inForceOn(day)) continue;
    if (!row.matches(day, kinds.of(day), hebrewDate: hebrewDate)) continue;
    inForce.add(row);
  }

  Row? winner;
  for (final row in inForce) {
    if (row.op != RowOp.set) continue;
    if (winner == null) {
      winner = row;
      continue;
    }
    // Narrower fact wins; then the plan's own row order breaks a tie (`R15`) — **and the later
    // row is the one that decides**, because the table is append-ordered and a correction is
    // written after what it corrects (`R17`). `rowsAmount` answers the same question for a
    // caller holding only a table, and the two must not disagree about which row wins.
    if (row.when.specificity >= winner.when.specificity) {
      winner = row;
    }
  }

  if (winner == null) return const AskNone('not scheduled');

  final base = _unitsFor(winner.amount, plan, node, day, log, sefers);
  if (base == null) return AskNone('row ${winner.id} asks for no unit');

  var total = base;
  final addedBy = <String>[];
  for (final row in inForce) {
    if (row.op != RowOp.add) continue;
    final extra = _unitsFor(row.amount, plan, node, day, log, sefers);
    if (extra == null) continue;
    total += extra;
    addedBy.add(row.id);
  }

  // Spillover answers one question — where does the shortfall go? — in units (catch-up) or in days
  // (slide). The ask today is the same either way: do the work. Slide differs only in where the
  // finish date lands, which is a projection, not an amount (`plan_rate` already extends it).
  //
  // **A day that asks for nothing absorbs nothing.** `R4`'s zero is a deliberate day off, and a day
  // off that hands back yesterday's debt is not a day off — it is the catch-up day the user did not
  // ask for, which makes "spillover must step over a rest day" true of the history and false of the
  // day it lands on.
  if (withSpillover && total > 0 && plan.spillover != Spillover.ignore) {
    total += shortfallBefore(
      plan: plan,
      item: item,
      scope: node,
      day: day,
      kinds: kinds,
      log: log,
      sefers: sefers,
      cycleUnit: cycleUnit,
    );
  }

  // Never ask for more units than the scope has left (`R25`). The ledger offers a tick per unit it
  // can place, so a day sheet asking for six over four remaining units is a number nobody can answer
  // — and it came from the shortfall being capped by the remaining work while today's base ask was
  // added on top of the cap.
  //
  // The clamp reads the position **before** today (`R9`): a plan's ask must not shrink under the
  // user's finger as they tick it, and counting today's own marks here would do exactly that — the
  // first tick would cut the day from six to five.
  if (!node.wraps) {
    final end = node.endUnit ?? sefers.require(node.seferId).unitCount;
    final left =
        end -
        positionFor(plan: plan, scope: node, log: log, asOf: day.addDays(-1)) +
        1;
    if (total > left) total = left;
  }

  return AskCount(total, byRow: winner.id, addedBy: addedBy);
}

int? _unitsFor(
  Amount? amount,
  Plan plan,
  NodeScope scope,
  Day day,
  Log log,
  SeferIndex sefers,
) {
  if (amount == null) return null;
  switch (amount) {
    case CountAmount(:final units):
      return units;
    case BoundaryAmount(:final boundary):
      final sefer = sefers.require(scope.seferId);
      // **The position before the day, not on it.** What a day asked is a fact about that morning:
      // reading it with the day's own marks already applied makes today's ask shrink as the learner
      // works, so the same day would answer 11 at breakfast and 9 at lunch (`R9`, `R26`).
      final from = positionFor(
        plan: plan,
        scope: scope,
        log: log,
        asOf: day.addDays(-1),
      );
      return sefer.boundaryRemaining(boundary, from);
  }
}

/// Where the plan is holding: the first unit of its scope not done **for the plan**, or the scope's
/// start when it has none left (a wrapping range goes round again, `R6`).
int positionFor({
  required Plan plan,
  required NodeScope scope,
  required Log log,
  Day? asOf,
}) {
  final end = scope.endUnit ?? sefersUnbounded;
  final firstUndone = log.firstUndoneFor(
    plan.id,
    scope.seferId,
    scope.startUnit,
    end,
    asOf: asOf,
  );
  if (firstUndone != null) return firstUndone;
  return scope.startUnit;
}

/// A sentinel for "no end". A node scope with no `endUnit` is bounded by the sefer's own count at the
/// call site that has the sefer; here the log cannot walk past it.
const int sefersUnbounded = 1 << 30;

/// A chain advances in order. An item asks only once every earlier node item is done for the plan.
bool _isCurrent({
  required Plan plan,
  required Item item,
  required Log log,
  required SeferIndex sefers,
  Day? day,
}) {
  for (final other in plan.items) {
    if (other.id == item.id) return true;
    final scope = other.scope;
    if (scope is! NodeScope) continue;
    final end = scope.endUnit ?? sefers.require(scope.seferId).unitCount;
    if (log.firstUndoneFor(
          plan.id,
          scope.seferId,
          scope.startUnit,
          end,
          asOf: day,
        ) !=
        null) {
      return false;
    }
  }
  return true;
}

/// How much of this item's work is outstanding from the days before [day], for catch-up/slide.
///
/// Bounded to the last [spilloverWindow] days: a shortfall is a nudge, not a life sentence, and a
/// user who has been away for a year should get a recommendation to recompute rather than a single
/// day asking for 400 units.
const int spilloverWindow = 30;

int shortfallBefore({
  required Plan plan,
  required Item item,
  required NodeScope scope,
  required Day day,
  required DayKinds kinds,
  required Log log,
  required SeferIndex sefers,
  CycleUnit? cycleUnit,
}) {
  final end = scope.endUnit ?? sefers.require(scope.seferId).unitCount;
  var owed = 0;
  for (var i = 1; i <= spilloverWindow; i++) {
    final d = day.addDays(-i);
    final ask = askFor(
      plan: plan,
      item: item,
      day: d,
      kinds: kinds,
      log: log,
      sefers: sefers,
      plans: PlanIndex([plan]),
      withSpillover: false,
    );
    if (ask is! AskCount || ask.units == 0) continue;
    // **The last word on a unit that day is what counts, not the presence of a
    // tick.** A unit marked done and then taken back is not done, and counting
    // the raw marks made a catch-up ask for work the user had explicitly said
    // they had not done (`F11`) — which is the one direction this number must
    // never err in, because it hands back a smaller debt on a day the debt is the
    // whole point. `Log.doneOnFor` is the same fold the day sheet reads and the
    // same one an un-tick goes through, so the two cannot disagree about it.
    //
    // Candidates first, verdict second: the marks name which units were touched
    // that day, and the fold decides what each of them ended up as. Scanning
    // every unit of the scope instead would ask the log a question per unit per
    // day for a window of thirty.
    final marked = <int>{
      for (final m in log.forPlan(plan.id))
        if (m.isLearning && m.day == d && m.seferId == scope.seferId) m.unit,
    };
    var done = 0;
    for (final unit in marked) {
      // A mark outside the range this item covers is work done elsewhere, and
      // crediting it here would let a tick on last perek pay for this one.
      if (unit < scope.startUnit || unit > end) continue;
      if (log.doneOnFor(plan.id, scope.seferId, unit, d)) done++;
    }
    final gap = ask.units - done;
    if (gap > 0) owed += gap;
  }
  final remaining =
      end - positionFor(plan: plan, scope: scope, log: log, asOf: day) + 1;
  return owed > remaining ? remaining : owed;
}
