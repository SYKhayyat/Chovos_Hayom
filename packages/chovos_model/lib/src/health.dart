import 'ask.dart';
import 'day.dart';
import 'kind.dart';
import 'log.dart';
import 'plan.dart';
import 'preview.dart';

/// Why a plan asks nothing — **two different silences, two different sentences** (`R24`).
///
/// A plan whose item names a sefer that is gone *covers nothing*; a plan whose rows resolve to zero or
/// none for a stretch *asks nothing*. Neither may be rendered as an empty day: the user's conclusion
/// would be "the app is broken", with no visible evidence either way.
enum PlanHealth { fine, coversNothing, asksNothing }

PlanHealth healthOf({
  required Plan plan,
  required Day from,
  required Log log,
  required DayKinds kinds,
  required SeferIndex sefers,
  required PlanIndex plans,
  CycleUnit? cycleUnit,
  int days = 30,
}) {
  if (plan.items.isEmpty) return PlanHealth.asksNothing;

  var covers = false;
  for (final item in plan.items) {
    final scope = item.scope;
    if (scope is! NodeScope) continue;
    final sefer = sefers[scope.seferId];
    if (sefer == null) continue;
    final end = scope.endUnit ?? sefer.unitCount;
    if (end >= scope.startUnit) covers = true;
  }
  if (!covers && plan.items.any((i) => i.scope is NodeScope)) {
    return PlanHealth.coversNothing;
  }

  final ahead = preview(
    plan: plan,
    from: from,
    log: log,
    kinds: kinds,
    sefers: sefers,
    plans: plans,
    cycleUnit: cycleUnit,
    cap: days,
  );
  final askedSomething = ahead.days.take(days).any((d) => d.total > 0);
  return askedSomething ? PlanHealth.fine : PlanHealth.asksNothing;
}
