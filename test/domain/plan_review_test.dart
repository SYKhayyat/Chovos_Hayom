import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/review_due.dart';
import 'package:flutter_test/flutter_test.dart';

/// #50 / `R20` — a plan that asks to be reviewed, in the one shape there is.
///
/// **What this file holds now**: the boundary where an old file's `review` block
/// (a *schedule*: a date, a weekday, or every *n* days) becomes a review **step**
/// (a *scope*: windows of minimum age on an item), and the union a plan screen
/// asks for.
///
/// The two models are not the same statement and the migration does not pretend
/// they are. A schedule says *when to ask*; a window says *how old is old*. Two
/// of the three old forms convert exactly; `everyDays` does not, and the test
/// below pins which way it falls so nobody has to rediscover it from behaviour:
/// the same work, asked on more days.
final today = Day.of(DateTime.utc(2026, 3, 10));

/// The sefers these events belong to, numbered from 1 so an index is a number.
final catalog = Catalog(const [
  CatalogNode(
    id: 'n',
    parentId: null,
    name: 'N',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 1,
  ),
  CatalogNode(
    id: 'm',
    parentId: null,
    name: 'M',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 1,
  ),
]);

var _seq = 0;

LearningEvent done(
  int unit,
  int daysAgo, {
  String node = 'n',
  String? planId = 'p',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'me',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.done,
  // **By `Day` arithmetic, not by subtracting a `Duration`.** A calendar day is
  // 23, 24 or 25 hours and `Duration` is absolute elapsed time, so a subtraction
  // across a daylight-saving boundary lands on the wrong side of midnight — which
  // is the trap `Day` exists to close (`lib/core/day.dart`), and it caught this
  // test before it caught anything else.
  occurredAt: (today - daysAgo).midnight,
  loggedAt: (today - daysAgo).midnight,
  planId: planId,
);

/// A plan file carrying an old `review` block, in the shape it used to be saved.
Map<String, dynamic> fileWith(Map<String, dynamic>? review) => {
  'id': 'p',
  'name': 'P',
  'unitsPerDay': 2,
  'assignments': [const PlanAssignment(id: 'a', rule: DailyRule()).toJson()],
  'items': <dynamic>[],
  'review': ?review,
};

LearningPlan read(Map<String, dynamic> json) => LearningPlan.fromJson(json);

PlanItem? reviewStep(LearningPlan plan) {
  for (final item in plan.items) {
    if (item.isReview) return item;
  }
  return null;
}

LearningPlan planWith(List<PlanItem> steps) => LearningPlan(
  id: 'p',
  name: 'P',
  unitsPerDay: 2,
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  items: steps,
);

List<ReviewUnit> dueOf(LearningPlan plan, List<LearningEvent> events) =>
    ReviewDue.forPlan(
      plan: plan,
      day: today,
      info: dayInfoFor(today),
      log: LogToModel.of(events, catalog),
      catalog: catalog,
    );

void main() {
  setUp(() => _seq = 0);

  group('an old file', () {
    test('with no review block gains no step', () {
      expect(read(fileWith(null)).items, isEmpty);
    });

    test('reads a weekday schedule as a weekday row', () {
      // Saturday, the weekly chazara — the form the issue names.
      final plan = read(
        fileWith({
          'windowDays': 7,
          'when': {'kind': 'onWeekday', 'weekday': DateTime.saturday},
        }),
      );
      final step = reviewStep(plan)!;
      expect(step.windows, [7]);
      expect(step.reviewOf, 'p');
      expect(step.isReview, isTrue);
      expect(step.when.amountFor(Day.of(DateTime.utc(2026, 3, 14)), const {} , fallback: 0), 1);
      expect(step.when.amountFor(Day.of(DateTime.utc(2026, 3, 15)), const {}, fallback: 0), 0);
    });

    test('reads a date schedule as a date row', () {
      final plan = read(
        fileWith({
          'windowDays': 30,
          'when': {'kind': 'onDate', 'day': '2026-03-20'},
        }),
      );
      final step = reviewStep(plan)!;
      expect(step.windows, [30]);
      expect(
        step.when.amountFor(Day.of(DateTime.utc(2026, 3, 20)), const {}, fallback: 0),
        1,
      );
      expect(
        step.when.amountFor(Day.of(DateTime.utc(2026, 3, 21)), const {}, fallback: 0),
        0,
      );
    });

    test('reads a period as a window with no rows, which asks every day', () {
      // **The one form that does not convert exactly**, and the difference is
      // the point of `R20`: "every seventh day" is a schedule, "at least seven
      // days old" is a scope, and a scope asks on every day the plan runs. The
      // work asked for is the same; the days it is asked on go up, which is what
      // "a review you skipped is still owed tomorrow" means in practice.
      final plan = read(
        fileWith({
          'windowDays': 7,
          'when': {'kind': 'everyDays', 'days': 7, 'from': '2026-03-01'},
        }),
      );
      final step = reviewStep(plan)!;
      expect(step.windows, [7]);
      expect(step.when.rows, isEmpty);
      expect(
        step.when.amountFor(today, const {}, fallback: 0),
        0,
        reason: 'no rows means "the plan decides", not "never"',
      );
    });

    test('with a window of zero gains no step rather than a broken one', () {
      // A window of zero would make every unit ever touched due forever, which
      // reads as a working review and is a permanent backlog. Refused at the
      // boundary, where the bad number came from.
      final plan = read(
        fileWith({
          'windowDays': 0,
          'when': {'kind': 'onWeekday', 'weekday': DateTime.saturday},
        }),
      );
      expect(reviewStep(plan), isNull);
    });

    test('is imported with a step id that does not change on a second import', () {
      final json = fileWith({
        'windowDays': 7,
        'when': {'kind': 'onWeekday', 'weekday': DateTime.saturday},
      });
      expect(reviewStep(read(json))!.id, reviewStep(read(json))!.id);
    });

    test('is written back with no review block, so it cannot be imported twice', () {
      final plan = read(
        fileWith({
          'windowDays': 7,
          'when': {'kind': 'onWeekday', 'weekday': DateTime.saturday},
        }),
      );
      final again = read(plan.toJson());
      expect(again.items.where((i) => i.isReview), hasLength(1));
      expect(again.toJson().containsKey('review'), isFalse);
    });

    test('keeps the plan\'s own items beside the new step', () {
      final json = fileWith({
        'windowDays': 7,
        'when': {'kind': 'onWeekday', 'weekday': DateTime.saturday},
      });
      json['items'] = [
        const PlanItem(id: 'i1', nodeId: 's', startUnit: 1, endUnit: 10)
            .toJson(),
      ];
      final plan = read(json);
      expect(plan.items, hasLength(2));
      expect(plan.items.first.id, 'i1');
      expect(plan.items.last.isReview, isTrue);
    });
  });

  group('what a plan asks for review on a day', () {
    test('is nothing when it has no review step', () {
      expect(dueOf(planWith(const []), [done(1, 20)]), isEmpty);
    });

    test('is the union of its steps, one row per unit', () {
      // Two steps, two windows, one unit old enough for both: one unit is one
      // unit (#50), so the second step must not add a second row for it.
      final plan = planWith([
        PlanItem.review(id: 'r1', ofPlanId: 'p', windows: const [7]),
        PlanItem.review(id: 'r2', ofPlanId: 'p', windows: const [30]),
      ]);
      final due = dueOf(plan, [done(1, 40), done(2, 10)]);
      expect([for (final d in due) d.unitIndex], [1, 2]);
    });

    test('is nothing from a step that rests on the day', () {
      // `R3`: a step with rows is asked in its own words, and a row of 0 is how a
      // step rests for a day without being deleted.
      final plan = planWith([
        PlanItem.review(
          id: 'r1',
          ofPlanId: 'p',
          windows: const [7],
          when: WhenTable([WhenRow(kind: WhenKind.date, amount: 0, date: today.midnight)]),
        ),
        PlanItem.review(id: 'r2', ofPlanId: 'p', windows: const [30]),
      ]);
      final due = dueOf(plan, [done(1, 40), done(2, 10)]);
      expect([for (final d in due) d.unitIndex], [1]);
    });

    test('is nothing from a step that has not said how old old is', () {
      final plan = planWith([
        PlanItem.review(id: 'r1', ofPlanId: 'p', windows: const []),
      ]);
      expect(dueOf(plan, [done(1, 40)]), isEmpty);
    });

    test('carries the day the clock is counted from', () {
      final plan = planWith([
        PlanItem.review(id: 'r1', ofPlanId: 'p', windows: const [7]),
      ]);
      final due = dueOf(plan, [done(1, 9)]);
      expect(due.single.ageDays, 9);
      expect(Day.of(due.single.lastAt), today - 9);
    });
  });

  group('whether a step is asked on a day at all', () {
    test('with no rows it follows the plan', () {
      // The learning runs every day here, so the chazara is asked every day.
      final plan = planWith([
        PlanItem.review(id: 'r1', ofPlanId: 'p', windows: const [7]),
      ]);
      expect(
        ReviewDue.asksOn(
          plan.items.single,
          plan,
          dayInfoFor(today),
          const {},
        ),
        isTrue,
      );
    });

    test('with rows it is asked in its own words, and 0 means no', () {
      final plan = planWith([
        PlanItem.review(
          id: 'r1',
          ofPlanId: 'p',
          windows: const [7],
          when: WhenTable([WhenRow(kind: WhenKind.date, amount: 0, date: today.midnight)]),
        ),
      ]);
      expect(
        ReviewDue.asksOn(
          plan.items.single,
          plan,
          dayInfoFor(today),
          const {},
        ),
        isFalse,
      );
    });
  });
}
