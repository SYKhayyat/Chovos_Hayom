import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_model/chovos_model.dart' as model;
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'plan_ask_reference.dart';
import 'package:chovos_hayom/domain/usecases/day_ledger.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/layer_roles.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// #42's day ledger: a day's units come from the plan, ticked against the log.
///
/// **The two claims this file exists to keep apart.** A unit ticked in the
/// *calendar* is a fact about the world, so every other view must know at once.
/// A unit ticked in the *unit grid* is still a unit the plan asked for — it must
/// not disappear from the plan, or the calendar stops being worth opening and
/// the gap between planned and done is gone with it.
var _seq = 0;
LearningEvent done(
  String node,
  int unit,
  DateTime day, {
  String? planId = 'daf-yomi',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'p',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.done,
  occurredAt: day,
  loggedAt: day,
  planId: planId,
);

LearningEvent reviewed(
  String node,
  int unit,
  DateTime day, {
  String? planId = 'daf-yomi',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'p',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.reviewed,
  occurredAt: day,
  loggedAt: day,
  planId: planId,
);

final thursday = DateTime.utc(2026, 3, 5);
final monday = DateTime.utc(2026, 3, 2);

final catalog = Catalog([
  const CatalogNode(
    id: 'root',
    parentId: null,
    name: 'Root',
    kind: NodeKind.category,
  ),
  const CatalogNode(
    id: 'shabbos',
    parentId: 'root',
    name: 'Shabbos',
    kind: NodeKind.leaf,
    unitLabel: UnitLabel.daf,
    unitCount: 10,
    unitOffset: 2,
  ),
]);

LearningPlan plan({int unitsPerDay = 3, PlanPacing? pacing}) => LearningPlan(
  id: 'daf-yomi',
  name: 'Daf Yomi',
  unitsPerDay: unitsPerDay,
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  items: const [PlanItem(id: 'i1', nodeId: 'shabbos')],
  pacing: pacing ?? AmountPerDay(unitsPerDay),
);

/// The ledger, with the amount supplied the way production supplies it.
///
/// `DayLedger` no longer composes the amount — it takes an `AskAmount`, because the app's
/// answer to "how much does this plan ask today" comes from the model package now. This file
/// still asks the **reference** implementation, which is the specification the package is
/// held to, so these expectations keep their meaning.
List<LedgerUnit> unitsFor(
  LearningPlan plan,
  // The catalog is the file's own, as every call site passes it; the parameter stays so the
  // call sites keep their shape.
  Catalog unusedCatalog,
  LogFold fold,
  Day on, {
  LayerRoles? layers,
  DayTypesOf dayTypes = noDayTypes,
  List<LearningEvent> events = const [],
}) => DayLedger.unitsFor(
  plan,
  catalog,
  fold,
  on,
  ask: (p, d) => PlanAskReference.amountFor(
    plan: p,
    day: d,
    info: dayInfoFor(d),
    catalog: catalog,
    fold: fold,
    dayTypes: dayTypes(d),
  ),
  modelLog: modelLogOf(events),
  layers: layers,
  dayTypes: dayTypes,
);

/// The package's view of the same events the fold was built from.
///
/// In production both are built from **one emission** of `eventsProvider`; here a caller that
/// cares about the due set passes the events it folded, and one that does not passes nothing.
model.Log modelLogOf(List<LearningEvent> events) =>
    LogToModel.of(events, catalog);

void main() {
  setUp(() => _seq = 0);

  final day = Day.of(thursday);

  group('a day owes what the plan asks', () {
    test('with nothing done, the first units are all owed', () {
      final units = unitsFor(plan(), catalog, FoldLog.fold([]), day);
      expect(units, hasLength(3));
      expect(units.map((u) => u.unitIndex), [2, 3, 4]);
      expect(DayLedger.owed(units), 3);
      expect(DayLedger.doneOnDay(units), 0);
    });

    test('the amount decides how many', () {
      expect(
        unitsFor(
          plan(unitsPerDay: 5),
          catalog,
          FoldLog.fold([]),
          day,
        ),
        hasLength(5),
      );
    });

    test(
      'a day asking for nothing has no ledger, rather than an empty one',
      () {
        // A deliberate zero is a day off, and a day off is not a day of six
        // outstanding units — the distinction the whole planner keeps.
        const off = LearningPlan(
          id: 'off',
          name: 'Off',
          unitsPerDay: 0,
          assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [PlanItem(id: 'i1', nodeId: 'shabbos')],
        );
        expect(
          unitsFor(off, catalog, FoldLog.fold([]), day),
          isEmpty,
        );
      },
    );

    test('a plan asking for more than its sefer has is short, not padded', () {
      // Shabbos here holds 10 units, so a plan asking 30 gets 10 — and the
      // shortfall is visible as a short list rather than as the same unit
      // offered three times, which the log has no events for.
      final units = unitsFor(
        plan(unitsPerDay: 30),
        catalog,
        FoldLog.fold([]),
        day,
      );
      expect(units, hasLength(10));
      expect(units.map((u) => u.unitIndex).toSet(), hasLength(10));
    });
  });

  group('ticking, in both directions of the asymmetry', () {
    test('a unit ticked in the calendar shows as done here', () {
      final fold = FoldLog.fold([done('shabbos', 2, thursday)]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(units.first.doneHere, isTrue);
      expect(DayLedger.doneOnDay(units), 1);
      expect(DayLedger.owed(units), 2);
    });

    test('a unit ticked in the GRID is still in the plan’s list', () {
      // **The claim that matters most.** A grid tick carries no plan id — it is
      // a fact about the learner — and it must still leave the unit in the day's
      // ledger, because the plan still asks for it. A ledger built from the log
      // would drop it and the calendar would stop showing what is outstanding.
      final fold = FoldLog.fold([done('shabbos', 2, thursday)]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(
        units,
        hasLength(3),
        reason: 'the plan asks for three, so three rows are shown',
      );
      expect(
        units.map((u) => u.unitIndex),
        contains(2),
        reason: 'and the one already done is one of them, ticked',
      );
    });

    test('a unit done on ANOTHER day is neither done here nor outstanding', () {
      // Ticking it Thursday when you did it Monday does not make Thursday look
      // done — and it is not work still owed either. Shown, and its own state.
      //
      // **Unit 3 and not unit 2**, because the day's list now starts where the
      // learner is (`F27`): a unit the plan has already finished is behind the
      // window, and this state is visible only for a unit still in it — one the
      // plan owes and the log has an earlier answer for.
      final fold = FoldLog.fold([done('shabbos', 3, monday)]);
      final units = unitsFor(plan(), catalog, fold, day);
      final u = units[1];
      expect(u.doneHere, isFalse);
      expect(u.doneElsewhere, isTrue);
      expect(u.doneOn, Day.of(monday));
      // **Owed counts only what was never done**, so it is 2 and not 3. The
      // unit done on Monday is not work still outstanding — it is a fact about
      // Monday, and adding it to today's outstanding would tell the learner they
      // owe something they already did. It has its own state, and its own count.
      expect(DayLedger.owed(units), 2);
      expect(DayLedger.doneOnDay(units), 0);
      expect(units.where((u) => u.doneElsewhere), hasLength(1));
    });

    test('so the three states are distinct and countable', () {
      final fold = FoldLog.fold([
        done('shabbos', 2, thursday), // done here
        done('shabbos', 3, monday), // done elsewhere
        // 4 never done
      ]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(units[0].doneHere, isTrue);
      expect(units[1].doneElsewhere, isTrue);
      expect(units[2].doneCount, 0);
      expect(DayLedger.doneOnDay(units), 1);
    });
  });

  group('a unit done twice', () {
    test('keeps the count and is done here once, not twice', () {
      // Two plans covering it, both ticked on this day. The count is two — the
      // owner's ruling — but the row is a single unit, and a day does not offer
      // the same daf twice because two of its plans asked for it.
      final fold = FoldLog.fold([
        done('shabbos', 2, thursday, planId: 'daf-yomi'),
        done('shabbos', 2, thursday, planId: 'slow'),
      ]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(units, hasLength(3));
      // **One, not two** — the count is now this plan's own passes (R2). The
      // other plan's tick is still in the log and still learning the unit; it is
      // simply not this plan's work to count, which is the whole point of
      // provenance being membership. The row is still done here, so a day never
      // offers the same daf twice because two of its plans asked for it.
      expect(units.first.doneCount, 1);
      expect(units.first.doneHere, isTrue);
      expect(units.first.recordedNotCounted, isFalse);
    });

    test('and done long ago and now reads as two, not one', () {
      final fold = FoldLog.fold([
        done('shabbos', 2, DateTime.utc(2019, 5, 1)),
        done('shabbos', 2, thursday),
      ]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(units.first.doneCount, 2);
      expect(
        units.first.doneOn,
        day,
        reason: 'the latest day is what "when" means',
      );
    });
  });

  group('un-ticking', () {
    test('makes a unit outstanding again', () {
      final fold = FoldLog.fold([
        done('shabbos', 2, thursday),
        LearningEvent(
          id: 'u1',
          profileId: 'p',
          nodeId: 'shabbos',
          unitIndex: 2,
          action: EventAction.undone,
          occurredAt: thursday,
          loggedAt: thursday,
        ),
      ]);
      final units = unitsFor(plan(), catalog, fold, day);
      expect(units.first.doneHere, isFalse);
      expect(units.first.doneCount, 0);
      expect(DayLedger.owed(units), 3);
    });
  });

  group('across several plans', () {
    test('each plan gets its own ledger, and a silent one is dropped', () {
      const off = LearningPlan(
        id: 'off',
        name: 'Off',
        unitsPerDay: 0,
        assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
        items: [PlanItem(id: 'i1', nodeId: 'shabbos')],
      );
      final ledgers = DayLedger.forDay(
        [plan(), off],
        catalog,
        FoldLog.fold([]),
        day,
        ask: (p, d) => PlanAskReference.amountFor(
          plan: p,
          day: d,
          info: dayInfoFor(d),
          catalog: catalog,
          fold: FoldLog.fold([]),
        ),
        modelLog: LogToModel.of(const [], catalog),
      );
      expect(ledgers, hasLength(1), reason: 'the day off has nothing to show');
      expect(ledgers.single.plan.id, 'daf-yomi');
    });
  });

  group('a review step on the day', () {
    // A plan that learns three a day and, beside it, goes over whatever this
    // plan has not touched for a week.
    LearningPlan withReview({List<int> windows = const [7]}) => LearningPlan(
      id: 'daf-yomi',
      name: 'Daf Yomi',
      unitsPerDay: 3,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [
        const PlanItem(id: 'i1', nodeId: 'shabbos'),
        PlanItem.review(id: 'rev', ofPlanId: 'daf-yomi', windows: windows),
      ],
      pacing: const AmountPerDay(3),
    );
    final tenDaysAgo = thursday.subtract(const Duration(days: 10));
    List<LedgerUnit> ledger(List<LearningEvent> events) => unitsFor(
      withReview(),
      catalog,
      FoldLog.fold(events),
      day,
      events: events,
    );

    test('the due set is added after the sefer work, not counted in the rate',
        () {
      // Five dapim and a chazara is not six dapim: the review is derived work
      // over what the plan already covered, so the rate stays three.
      final units = ledger([done('shabbos', 2, tenDaysAgo)]);
      expect(units, hasLength(4));
      expect(units.take(3).map((u) => u.isReview), [false, false, false]);
      final last = units.last;
      expect(last.isReview, isTrue);
      expect(last.unitIndex, 2);
    });

    test('a pass today keeps the row and shows it done', () {
      // **The day's list is fixed** (`R9`): ticking a review must not delete the
      // row. And it is the same mark as any other tick — the chazara pass on this
      // plan — so there is no second write path and no separate write door.
      final units = ledger([
        done('shabbos', 2, tenDaysAgo),
        done('shabbos', 2, thursday),
      ]);
      expect(units.last.isReview, isTrue);
      expect(units.last.doneHere, isTrue);
    });

    test('a pass for another plan does not tick this one', () {
      // `R2`: provenance is membership, and a review row is owed by *this* plan.
      final units = ledger([
        done('shabbos', 2, tenDaysAgo),
        done('shabbos', 2, thursday, planId: 'other'),
      ]);
      expect(units.last.doneHere, isFalse);
    });

    test('a chazara recorded from the chazara screen is not owed here', () {
      // A `reviewed` mark on the plan restarts its clock, so the unit leaves the
      // due set — the work is on the page, recorded where it was done, and the
      // day sheet does not ask for it a second time.
      final units = ledger([
        done('shabbos', 2, tenDaysAgo),
        reviewed('shabbos', 2, thursday),
      ]);
      expect(units.where((u) => u.isReview), isEmpty);
    });

    test('no windows, no rows — the step has not said what it wants', () {
      final units = unitsFor(
        withReview(windows: const []),
        catalog,
        FoldLog.fold([done('shabbos', 2, tenDaysAgo)]),
        day,
      );
      expect(units.where((u) => u.isReview), isEmpty);
    });

    test('and a day off for the step rests the chazara, not the sefer', () {
      // The step's own rows speak for it; with none it takes the plan's day,
      // with rows it takes its own — so a review can rest on a day the learning
      // does not, and the other way round.
      final resting = LearningPlan(
        id: 'daf-yomi',
        name: 'Daf Yomi',
        unitsPerDay: 3,
        assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
        items: [
          const PlanItem(id: 'i1', nodeId: 'shabbos'),
          PlanItem.review(
            id: 'rev',
            ofPlanId: 'daf-yomi',
            windows: const [7],
            when: WhenTable.ofParts(dates: {day: 0}),
          ),
        ],
        pacing: const AmountPerDay(3),
      );
      final units = unitsFor(
        resting,
        catalog,
        FoldLog.fold([done('shabbos', 2, tenDaysAgo)]),
        day,
      );
      expect(units, hasLength(3), reason: 'the sefer work carries on');
      expect(units.where((u) => u.isReview), isEmpty);
    });
  });
}
