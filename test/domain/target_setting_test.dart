import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/target_setting.dart';
import 'package:flutter_test/flutter_test.dart';

/// **A finish date is one write with two doors** — a sefer's own flag, and the
/// calculator's "keep this". This is that write.
///
/// It used to be `GoalsController.setGoal`: a `Map<String, DateTime>` keyed by
/// node, owned by nobody, checked by `GoalEvaluator`, reported on a screen of its
/// own and round-tripped in its own backup key. A target is a plan's `finishBy`
/// now (`R22`), so setting one has to answer a question the map never had to:
/// **which plan carries this date?** — and the answer is "the one that already
/// covers the sefer, or a new one".
void main() {
  final catalog = Catalog(const [
    CatalogNode(
      id: 'root',
      parentId: null,
      name: 'Root',
      kind: NodeKind.category,
    ),
    CatalogNode(
      id: 'shas',
      parentId: 'root',
      name: 'Shas',
      kind: NodeKind.category,
    ),
    CatalogNode(
      id: 'shas.moed',
      parentId: 'shas',
      name: 'Moed',
      kind: NodeKind.category,
    ),
    CatalogNode(
      id: 'shas.moed.shabbos',
      parentId: 'shas.moed',
      name: 'Shabbos',
      kind: NodeKind.leaf,
      unitLabel: UnitLabel.daf,
      unitCount: 156,
      unitOffset: 2,
    ),
    CatalogNode(
      id: 'shas.moed.eruvin',
      parentId: 'shas.moed',
      name: 'Eruvin',
      kind: NodeKind.leaf,
      unitLabel: UnitLabel.daf,
      unitCount: 104,
      unitOffset: 2,
    ),
  ]);

  final shabbos = catalog.byId('shas.moed.shabbos')!;
  final moed = catalog.byId('shas.moed')!;
  final today = Day.of(DateTime(2026, 1, 1));
  final target = Day.of(DateTime(2026, 3, 1));

  LearningPlan plan({
    required String id,
    required List<PlanItem> items,
    PlanPacing pacing = const AmountPerDay(5),
  }) => LearningPlan(id: id, name: id, unitsPerDay: 5, items: items, pacing: pacing);

  test('a sefer with no plan gets one: the date and the rate it implies', () {
    final made = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: target,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: const [],
    )!;

    expect(made.items, hasLength(1));
    expect(made.items.single.nodeId, 'shas.moed.shabbos');
    // The position the log has reached, not the sefer's first daf: a plan created
    // today for a sefer already begun must plan the part that is left (`R2a`).
    expect(made.items.single.startUnit, 3);
    expect(made.items.single.finishBy, target);
    // The date lives on the step and nowhere else: one field for the banner to
    // read and the remove button to clear. The rate is a separate fact.
    expect(made.pacing, const AmountPerDay(3));
    // 156 dapim over 59 days, rounded up. `R8` says pacing is a check and never a
    // source of amounts, so the rate has to be written as well or the plan would
    // ask for nothing on its first day — which is what would make the fast path
    // slower than the object it replaced.
    expect(made.unitsPerDay, 3);
    expect(made.startDay, today);
  });

  test('a sefer that a plan already covers takes the date on that step', () {
    final existing = plan(
      id: 'chain',
      items: const [
        PlanItem(id: 'chain-1', nodeId: 'shas.moed.shabbos'),
        PlanItem(id: 'chain-2', nodeId: 'shas.moed.eruvin'),
      ],
    );

    final edited = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: target,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: [existing],
    )!;

    expect(edited.id, 'chain', reason: 'the same plan, edited');
    expect(edited.items, hasLength(2));
    expect(edited.items[0].finishBy, target);
    expect(
      edited.items[1].finishBy,
      isNull,
      reason: 'a date on one step must not appear on its neighbour',
    );
    // Nothing else about the plan moves: this is a date, not a re-plan.
    expect(edited.unitsPerDay, existing.unitsPerDay);
    expect(edited.pacing, existing.pacing);
  });

  test('a category step covers the leaves beneath it', () {
    // "Moed by Purim" is a statement about the leaves under Moed, so a date set
    // on Shabbos belongs on that step rather than on a second plan over Shabbos.
    final existing = plan(
      id: 'chain',
      items: const [PlanItem(id: 'chain-1', nodeId: 'shas.moed')],
    );

    final edited = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: target,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: [existing],
    )!;

    expect(edited.id, 'chain');
    expect(edited.items.single.finishBy, target);
  });

  test('a review step never covers a sefer', () {
    // A review carries no `nodeId` and its scope is the log, not a sefer (`R20`),
    // so it cannot be the plan a date is pinned to.
    final review = plan(
      id: 'with-review',
      items: [PlanItem.review(id: 'rev', ofPlanId: 'with-review', windows: const [7])],
    );

    final made = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: target,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: [review],
    )!;

    expect(made.id, isNot('with-review'));
    expect(made.items.single.finishBy, target);
  });

  test('a category of its own starts at its beginning, not at a leaf unit', () {
    // One `startUnit` cannot say "skip the leaves I have finished and not the
    // others", so a category plan is the whole subtree — its remainder is a
    // little too large, which is a target that asks more, never one that asks
    // for units already done.
    final made = TargetSetting.forNode(
      catalog: catalog,
      node: moed,
      target: target,
      today: today,
      remaining: 260,
      firstUnit: 3,
      plans: const [],
    )!;
    expect(made.items.single.nodeId, 'shas.moed');
    expect(made.items.single.startUnit, isNull);
  });

  test('nothing left to plan is refused rather than dated', () {
    expect(
      TargetSetting.forNode(
        catalog: catalog,
        node: shabbos,
        target: target,
        today: today,
        remaining: 0,
        firstUnit: null,
        plans: const [],
      ),
      isNull,
    );
  });

  test('a date in the past still asks for one a day', () {
    final made = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: today - 5,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: const [],
    )!;
    expect(
      made.unitsPerDay,
      1,
      reason: 'a plan that asks 0 can never finish, which reads as broken',
    );
  });

  test('removing a date is the exact inverse of setting one', () {
    final dated = TargetSetting.forNode(
      catalog: catalog,
      node: shabbos,
      target: target,
      today: today,
      remaining: 156,
      firstUnit: 3,
      plans: const [],
    )!;

    final cleared = TargetSetting.withoutTarget(
      catalog: catalog,
      node: shabbos,
      plans: [dated],
    )!;
    expect(cleared.items.single.finishBy, isNull);
    // No plan is deleted and no amount changes, so undoing the removal is
    // writing [dated] back — which is why the banner's undo stores the plan.
    expect(cleared.id, dated.id);
    expect(cleared.unitsPerDay, dated.unitsPerDay);

    // And a step with no date is not a change.
    expect(
      TargetSetting.withoutTarget(
        catalog: catalog,
        node: shabbos,
        plans: [cleared],
      ),
      isNull,
    );
  });
}
