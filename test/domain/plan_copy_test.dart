import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_copy.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// `R23` / `S14`: a template is a plan you copy.
///
/// The model has no template noun, so the whole feature is this one transformation —
/// and the two ways to get it wrong are opposite: copy too little and the copy is a
/// different plan wearing the same name, copy too much (the history) and the user's new
/// plan starts claiming work they already did.
void main() {
  final start = Day.of(DateTime.utc(2026, 1, 5));

  LearningPlan source({String? reviewOf, List<PlanItem> extra = const []}) =>
      LearningPlan(
        id: 'daf',
        name: 'Daf Yomi',
        unitsPerDay: 7,
        until: 'perek',
        startDay: start,
        spillover: SpilloverMode.slide,
        flowsToNextItem: true,
        pacing: FinishBy(start + 30),
        when: const WhenTable([
          WhenRow(kind: WhenKind.weekday, amount: 3, weekday: DateTime.friday),
        ]),
        assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
        overrides: [PlanOverride(assignmentId: 'a', from: start, to: start + 2)],
        items: [
          const PlanItem(
            id: 'i1',
            nodeId: 'berachos',
            startUnit: 2,
            endUnit: 40,
            until: 'perek',
          ),
          ...extra,
        ],
      );

  test('every instruction travels, under a new id and name', () {
    final copy = PlanCopy.of(source(), id: 'daf-copy', name: 'Berachos again');
    expect(copy.id, 'daf-copy');
    expect(copy.name, 'Berachos again');
    expect(copy.unitsPerDay, 7);
    expect(copy.until, 'perek');
    expect(copy.startDay, start);
    expect(copy.spillover, SpilloverMode.slide);
    expect(copy.flowsToNextItem, isTrue);
    expect(copy.pacing.finishDay, start + 30);
    expect(copy.when.rows.single.amount, 3);
    expect(copy.assignments.single.id, 'a');
    expect(copy.overrides.single.from, start);
    expect(
      copy.items.single.until,
      'perek',
      reason: 'a boundary is an instruction, not history',
    );
  });

  test('the steps get new ids, and their bounds are untouched', () {
    final copy = PlanCopy.of(source(), id: 'daf-copy', name: 'copy');
    final original = source().items.single;
    final copied = copy.items.single;
    expect(copied.id, isNot(original.id));
    expect(copied.nodeId, original.nodeId);
    expect(copied.startUnit, original.startUnit);
    expect(copied.endUnit, original.endUnit);
  });

  test('a step that reviews its own plan reviews the copy', () {
    // **The one that would be invisible.** `R20` reads marks by plan id, so a copy
    // whose review step still named the original would spend its whole life reviewing
    // somebody else's learning — and the screen would say it was doing its job.
    final withReview = source(
      extra: [PlanItem.review(id: 'rev', ofPlanId: 'daf', windows: const [7])],
    );
    final copy = PlanCopy.of(withReview, id: 'daf-copy', name: 'copy');
    expect(copy.items[1].reviewOf, 'daf-copy');
    expect(copy.items[1].windows, const [7]);
  });

  test('and a step that reviews another plan still reviews that one', () {
    final thirdParty = source(
      extra: [PlanItem.review(id: 'rev', ofPlanId: 'chumash', windows: const [30])],
    );
    final copy = PlanCopy.of(thirdParty, id: 'daf-copy', name: 'copy');
    expect(
      copy.items[1].reviewOf,
      'chumash',
      reason: 'copying a plan does not change which plan it is about',
    );
  });

  test('the copy is a different plan to the model, not an equal one', () {
    final original = source();
    final copy = PlanCopy.of(original, id: 'daf-copy', name: 'copy');
    expect(copy == original, isFalse);
    expect(copy.items.single.id == original.items.single.id, isFalse);
  });
}
