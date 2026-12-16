import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_run.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'plan_ask_reference.dart';
import 'package:flutter_test/flutter_test.dart';

/// `R20`/`R21` — **a review step inside a plan**.
///
/// The due set itself is `ReviewDue`'s (`test/domain/review_due_test.dart`);
/// this file holds the step that carries it, and the two rules that keep such a
/// step from being mistaken for a sefer:
///
/// * It **never inherits the plan's rate**. A derived scope's amount is the set
///   (`R21`), and a rate falling through here would turn "review everything a
///   week old" into "review five units" — a number nobody wrote.
/// * It **adds nothing to what the plan covers**. A review is work over units
///   already counted, so counting them again in the plan's total would make a
///   plan claim more sefer than it names.
final today = Day.of(DateTime.utc(2026, 3, 10));

final catalog = Catalog([
  const CatalogNode(
    id: 'root',
    parentId: null,
    name: 'Root',
    kind: NodeKind.category,
  ),
  const CatalogNode(
    id: 'n',
    parentId: 'root',
    name: 'Sefer',
    kind: NodeKind.leaf,
    unitLabel: UnitLabel.daf,
    unitCount: 100,
    unitOffset: 2,
  ),
]);

LearningPlan plan({List<PlanItem>? items}) => LearningPlan(
  id: 'p',
  name: 'P',
  unitsPerDay: 5,
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  items:
      items ??
      const [PlanItem(id: 'work', nodeId: 'n', startUnit: 2, endUnit: 50)],
);

PlanItem review({List<int> windows = const [7]}) => PlanItem.review(
  id: 'rev',
  ofPlanId: 'p',
  windows: windows,
  label: 'Chazara',
);

DayInfo day() => dayInfoFor(today);

void main() {
  group('the step', () {
    test('is a review when it names a plan to review', () {
      expect(review().isReview, isTrue);
      expect(const PlanItem(id: 'i', nodeId: 'n').isReview, isFalse);
    });

    test('carries its windows and its label', () {
      final step = review(windows: const [7, 30]);
      expect(step.windows, [7, 30]);
      expect(step.label, 'Chazara');
      expect(step.nodeId, isEmpty, reason: 'a review covers no single sefer');
    });

    test('and two steps differing only in windows are different steps', () {
      expect(review(windows: const [7]), isNot(review(windows: const [30])));
      expect(
        review(windows: const [7]).hashCode,
        isNot(review(windows: const [30]).hashCode),
      );
    });

    test('survives a round trip through the file', () {
      final step = review(windows: const [7, 30]);
      final back = PlanItem.fromJson(step.toJson());
      expect(back, step);
      expect(back.windows, [7, 30]);
      expect(back.reviewOf, 'p');
    });

    test('editing its when table or its target keeps it a review', () {
      final step = review(windows: const [30]);
      expect(step.withFinishBy(today).reviewOf, 'p');
      expect(step.withFinishBy(today).windows, [30]);
    });

    test('a window of zero is refused rather than clamped', () {
      // A window of 0 makes every unit ever touched due forever: it looks like a
      // working review and is a permanent backlog.
      expect(
        () => PlanItem.fromJson({
          'id': 'r',
          'nodeId': '',
          'reviewOf': 'p',
          'windows': [0],
        }),
        throwsFormatException,
      );
    });
  });

  group('what it contributes', () {
    test('no amount of its own, whatever the plan asks', () {
      // `R21`: the amount is the set, and the set needs the log. Zero here is
      // "this is not the function that answers it", not "review nothing".
      expect(PlanAskReference.forItem(review(), plan(), day()), 0);
      expect(DayAmount.of(plan(), day()), 5, reason: 'the plan still asks 5');
    });

    test('an item row on a review step still asks nothing', () {
      // The one way to smuggle a number onto a derived scope. Refusing it at the
      // reader means no file can state an amount a review does not have.
      final step = review().withWhen(
        WhenTable.ofParts(dates: {today: 12}),
      );
      expect(PlanAskReference.forItem(step, plan(), day()), 0);
    });

    test('and no units of the plan either', () {
      // A review step resolves to no range, so it cannot make a plan "cover" the
      // units it reviews a second time.
      final p = plan(items: [review()]);
      expect(PlanRange.resolve(p, catalog, 0), isNull);
      expect(PlanRunProgress.totalUnits(p, catalog), isNull);
    });

    test('the plan still reports the work its other steps cover', () {
      final p = plan(
        items: [
          const PlanItem(id: 'work', nodeId: 'n', startUnit: 2, endUnit: 50),
          review(),
        ],
      );
      expect(PlanRange.rangesOf(p, catalog).length, 2);
      expect(PlanRange.rangesOf(p, catalog)[1], isNull);
      expect(PlanRunProgress.totalUnits(p, catalog), 49);
    });
  });
}
