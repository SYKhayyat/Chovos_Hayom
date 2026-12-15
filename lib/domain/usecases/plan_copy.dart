import 'learning_plan.dart';

/// **A template is a plan you copy** (`R23`, persona `S14`).
///
/// The model has no template noun and does not need one: what a user means by "make
/// me another one of those" is a plan with the same *instructions* and none of the
/// *history*, and the second half is not something to copy — it is not stored on the
/// plan at all. Progress lives in the log, keyed by plan id (`R2`), so a copy with a
/// new id starts at zero by construction, and no arithmetic is needed to say so.
///
/// **What is deliberately not copied: nothing.** Every instruction travels — the rate,
/// the table, the steps, the boundaries, the spillover mode, the target, the overrides
/// and the start day — because a template that quietly dropped one of them would be a
/// different plan wearing the same name, and the user would not find out until the
/// calendar disagreed with them.
class PlanCopy {
  const PlanCopy._();

  /// [plan] as a new plan with [id] and [name].
  ///
  /// **A step that reviews its own plan reviews the copy.** `reviewOf` naming [plan]'s
  /// id is a plan saying "review my own learning", and a copy whose review step still
  /// pointed at the original would quietly turn one plan's review into another's
  /// (`R20` reads marks by plan id, so the two would be reviewing different sefarim
  /// than the user believes). A review of a *third* plan is left alone: that is a
  /// statement about that plan and copying does not change it.
  static LearningPlan of(
    LearningPlan plan, {
    required String id,
    required String name,
    String Function(int index, PlanItem item)? itemId,
  }) => LearningPlan(
    id: id,
    name: name,
    assignments: plan.assignments,
    overrides: plan.overrides,
    displayCalendar: plan.displayCalendar,
    unitsPerDay: plan.unitsPerDay,
    until: plan.until,
    when: plan.when,
    spillover: plan.spillover,
    items: [
      for (var i = 0; i < plan.items.length; i++)
        _item(
          plan.items[i],
          newId: itemId?.call(i, plan.items[i]) ?? '$id-i${i + 1}',
          sourceId: plan.id,
          copyId: id,
        ),
    ],
    flowsToNextItem: plan.flowsToNextItem,
    startDay: plan.startDay,
    pacing: plan.pacing,
  );

  /// One step, with a fresh id and any self-review re-pointed.
  ///
  /// Item ids are unique **within a plan**, so a copy only has to be distinct from
  /// its siblings — but they are the key of a row's `itemId`, so they do have to be
  /// distinct, and reusing the original's would make a later edit of one plan's rows
  /// land on the other's.
  static PlanItem _item(
    PlanItem item, {
    required String newId,
    required String sourceId,
    required String copyId,
  }) => PlanItem(
    id: newId,
    nodeId: item.nodeId,
    label: item.label,
    startUnit: item.startUnit,
    endUnit: item.endUnit,
    wrapsRange: item.wrapsRange,
    when: item.when,
    finishBy: item.finishBy,
    until: item.until,
    reviewOf: item.reviewOf == sourceId ? copyId : item.reviewOf,
    windows: item.windows,
  );
}
