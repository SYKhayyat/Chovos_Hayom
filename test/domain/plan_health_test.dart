import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_health.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// `S19`: a plan that asks for nothing says so, rather than showing a rate of zero.
///
/// The finding was small and precise — the "names nothing" case had a flag and the
/// "asks nothing" case did not — and the way to get it wrong is to be too eager: a
/// plan with a base of zero and one weekday row of five asks on Fridays, and calling
/// that "asks nothing" would hide the only day it fires.
void main() {
  LearningPlan plan({
    int unitsPerDay = 0,
    WhenTable when = WhenTable.empty,
    List<PlanItem> items = const [
      PlanItem(id: 'i1', nodeId: 'shas.moed.shabbos'),
    ],
  }) => LearningPlan(
    id: 'p',
    name: 'P',
    unitsPerDay: unitsPerDay,
    when: when,
    items: items,
    assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  );

  test('a base rate of zero with nothing else is nothing', () {
    expect(PlanHealth.asksNothing(plan()), isTrue);
  });

  test('and any positive rate is not nothing', () {
    expect(PlanHealth.asksNothing(plan(unitsPerDay: 1)), isFalse);
  });

  test('a positive weekday row is not nothing, even on a base of zero', () {
    // The one that matters: this plan asks five on Fridays and nothing on the other
    // six days, and it is not a plan that asks nothing.
    expect(
      PlanHealth.asksNothing(
        plan(
          when: const WhenTable([
            WhenRow(kind: WhenKind.weekday, amount: 5, weekday: DateTime.friday),
          ]),
        ),
      ),
      isFalse,
    );
  });

  test('an `add` row is not nothing, whatever the base says', () {
    expect(
      PlanHealth.asksNothing(
        plan(
          when: const WhenTable([
            WhenRow(
              kind: WhenKind.weekday,
              amount: 5,
              weekday: DateTime.friday,
              add: true,
            ),
          ]),
        ),
      ),
      isFalse,
    );
  });

  test('a row of zero is still nothing', () {
    expect(
      PlanHealth.asksNothing(
        plan(
          when: const WhenTable([
            WhenRow(kind: WhenKind.weekday, amount: 0, weekday: DateTime.friday),
          ]),
        ),
      ),
      isTrue,
      reason: 'two ways of saying zero is still zero',
    );
  });

  test('a step with its own row is not nothing', () {
    expect(
      PlanHealth.asksNothing(
        plan(
          items: [
            const PlanItem(
              id: 'i1',
              nodeId: 'shas.moed.shabbos',
              when: WhenTable([
                WhenRow(kind: WhenKind.any, amount: 2),
              ]),
            ),
          ],
        ),
      ),
      isFalse,
      reason: 'the step asks even where the plan does not',
    );
  });

  test('a boundary asks by definition, so it is not nothing', () {
    expect(
      PlanHealth.asksNothing(
        plan(
          items: const [
            PlanItem(id: 'i1', nodeId: 'shas.moed.shabbos', until: 'perek'),
          ],
        ),
      ),
      isFalse,
    );
  });

  test('and a review step neither adds nor takes away the answer', () {
    // What a review asks is the set the log says is due (`R21`) — it can ask nothing
    // today and everything next week, so a plan is not "asks nothing" for having one.
    expect(
      PlanHealth.asksNothing(
        plan(
          items: [
            PlanItem.review(id: 'rev', ofPlanId: 'p', windows: const [7]),
          ],
        ),
      ),
      isTrue,
      reason: 'the plan itself still asks nothing; the review is derived',
    );
  });
}
