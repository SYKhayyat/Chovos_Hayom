import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../entities/catalog.dart';
import '../entities/catalog_node.dart';
import '../entities/enums.dart';
import '../entities/learning_event.dart';
import '../entities/perek_map.dart';
import 'item_when.dart';
import 'learning_plan.dart';
import 'recurrence.dart';

/// **The app's plans and log, as the model package's own types** (`comtai` #3, step 3).
///
/// `LearningPlan` is how the app stores a plan and `model.Plan` is what the package's own
/// solvers read. The two are not the same shape, and the differences are statements rather
/// than accidents:
///
/// * the app keeps a plan's **firing** in `assignments` (a recurrence rule) and its
///   **amount** in `when` rows; the package keeps both in one table — a row says when it
///   fires *and* how much;
/// * the app's units are the sefer's **printed** numbers (a masechta may start at daf ב) and
///   the package's are 1-based indices, so every range shifts by the sefer's offset;
/// * the app's event is dated by `occurredAt` and ordered by `loggedAt`; the package's mark
///   carries one `Day` (the day the work counts on) and one `seq` (its place in the log).
///
/// Each of those is written once, here, so that no reader has to work it out again — and so
/// that the day the app stops computing an amount for itself, the answer it was giving is
/// already known to be the one the package gives (`test/domain/plan_conversion_test.dart`,
/// `test/domain/amount_parity_test.dart`).
class PlanToModel {
  PlanToModel._();

  /// The boundary name the catalog's perek map speaks for (`R25`).
  static const String perekBoundary = 'perek';

  /// [plan] as the package's, given the catalog (for ranges) and the perek maps.
  ///
  /// [perakim] answers "where do this sefer's perakim begin" for a node id, exactly as
  /// [LearningPlan] readers already ask it, and is null when this build has no table.
  static model.Plan of(
    LearningPlan plan,
    Catalog catalog, {
    PerekMap? Function(String nodeId)? perakim,
  }) {
    final steps = plan.items.isEmpty
        ? <PlanItem?>[null]
        : plan.items.map<PlanItem?>((item) => item).toList();
    final rule = plan.assignments.isEmpty ? null : plan.assignments.first.rule;
    // **A plan with no rule asks its stated amount every day, and that is the app's own reading.**
    // `DayAmount.of` falls back to `unitsPerDay` for *any* day — the rule decides which days a
    // *step* speaks on, not whether the plan asks at all — so a file written before the editor
    // asked for a sefer (and any plan whose rows were never given a calendar) must convert to an
    // `AnyDay` row rather than to no rows. Converting it to nothing made a plan with a target read
    // as asking nothing, which is the one answer a rate may not give.
    final firings = rule == null
        ? const <model.When>[model.AnyDay()]
        : firingsOf(rule);

    final rows = <model.Row>[];
    var n = 0;

    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      // **A step the plan never reaches asks nothing.** `flowsToNextItem` off means the plan
      // stops at its first step; the package's own rule ("an item does not ask until the one
      // before it is finished") is `flowsToNextItem` *on*. Giving an unreachable step rows
      // would have it ask on a day the app never gets to.
      //
      // **A review step is not a link in that chain.** What it asks is derived from the log
      // and it runs on the plan's days whatever the chain is doing — the app's own day sheet
      // shows review rows with `flowsToNextItem` off — so it keeps its rows either way.
      final isReview = step != null && step.isReview;
      if (i > 0 && !plan.flowsToNextItem && !isReview) continue;

      final itemId = step?.id ?? 'i-days';
      void addRow(model.When when, model.Amount? amount, {model.RowOp? op}) {
        rows.add(
          model.Row(
            id: 'r${n++}',
            itemId: itemId,
            when: when,
            op: op ?? model.RowOp.set,
            from: const model.Day(0),
            amount: amount,
          ),
        );
      }

      if (isReview) {
        // **A review is a derived scope** (`R20`, `R21`): its rows say *when it runs*, and
        // its amount is the set the log says is due — which is why a review row cannot
        // carry one, and the model refuses a row that tries.
        //
        // **The step's own rows come first** (`R3`). A review step that names its days — "the
        // chazara rests on Shabbos while the learning carries on" — says so with its own table,
        // and the plan's firing is only the fallback. A row of `0` is a rest, and the way to say
        // "this step does not run here" in a table of null amounts is to leave the row out.
        final own = [
          for (final row in step.when.rows)
            // A row that asks for nothing is a rest, and a row that carries no condition is not a
            // rule at all — neither can be a day this review runs on.
            if (row.amount > 0) ?_whenOf(row),
        ];
        // **A step with a table of its own is the whole statement** (`R3`), so a table of nothing
        // but a rest is a step that runs nowhere — not a step that falls back to the plan's days.
        for (final when in step.when.rows.isEmpty ? firings : own) {
          addRow(when, null);
        }
        continue;
      }

      // **The fallback amount first, its table second — the order is the rule** (`R3`). The base is
      // what the step falls back to: its stated rate, or — where this build has the sefer's perek
      // map — the boundary (`R25`). A row of the step's own table that is *equally specific* must
      // still win, because the step in hand speaks before the plan, and "equally specific → the
      // later row wins" (`R17`) is what decides it. Written the other way round, a step saying
      // "seven, whatever the plan says" would be overruled by the plan's own three.
      //
      // **A boundary this build cannot read is the rate, not nothing.** The boundary is a
      // promise about the learner; a missing map is a fact about the data, and the wrong
      // answer to give the first is "you owe nothing". The app's `_boundaryBase` makes the
      // same call at the point it reads the map, so this is where the two could have
      // disagreed and instead agree by construction: without a map no boundary row exists.
      final boundary = _boundaryOf(step, plan, catalog, perakim);
      if (boundary != null) {
        for (final when in firings) {
          addRow(when, model.BoundaryAmount(boundary));
        }
      } else if (plan.unitsPerDay > 0) {
        for (final when in firings) {
          addRow(when, model.CountAmount(plan.unitsPerDay));
        }
      }

      // The step's own table, and the plan's where the step has none (`R3`).
      final table = step != null && step.when.rows.isNotEmpty
          ? step.when.rows
          : plan.when.rows;
      for (final row in table) {
        final when = _whenOf(row);
        // A malformed row is dropped rather than converted into a condition that matches nothing:
        // see `WhenRow.toModel`.
        if (when == null) continue;
        addRow(
          when,
          model.CountAmount(row.amount),
          op: row.add ? model.RowOp.add : null,
        );
      }

      // **A window the plan is moved off is a row that asks for no unit, not a row of `0`.**
      // `PlanOverride` is a run of days on which an assignment does not fire (`R16`), and it is
      // written by files from before the day sheet learned to clear a plan with a date row. The
      // two are different statements and the package already has both: `AskNone` is "not
      // scheduled", `AskCount(0)` is "scheduled and nothing here" (`R4`). Converting an override
      // to nothing at all — which is what this did until now — made an old plan keep asking on
      // days its owner had moved it off.
      //
      // Only the assignment this conversion actually reads can be honoured: `firings` comes from
      // `assignments.first`, so an override naming another one describes a firing that is not in
      // this plan's rows either way.
      if (plan.assignments.isNotEmpty) {
        for (final moved in plan.overrides) {
          if (moved.assignmentId != plan.assignments.first.id) continue;
          addRow(
            model.OnRange(dayOf(moved.from.midnight), dayOf(moved.to.midnight)),
            null,
          );
        }
      }
    }

    return model.Plan(
      id: plan.id,
      name: plan.name,
      items: [
        for (var i = 0; i < steps.length; i++)
          model.Item(
            id: steps[i]?.id ?? 'i-days',
            label: steps[i]?.label,
            scope: _scopeOf(steps[i], plan, catalog),
            // **A step's own deadline is the step's, and `null` is "this step does not speak for
            // itself"** (`R22`) — which is the package's own reading too: `_targetOf` falls back
            // to the plan's pacing. Copying the plan's pacing onto every step (what this did
            // until a round trip asked a step with its own date) made `Item.pacing` a second copy
            // of `Plan.pacing` and lost the difference between a step with no deadline and one
            // whose deadline happens to be the plan's.
            pacing: switch (steps[i]?.finishBy) {
              final day? => model.FinishBy(model.Day(day.ordinal)),
              null => null,
            },
          ),
      ],
      rows: rows,
      spillover: _spilloverOf(plan),
      // **The plan's own target** (`R8`): a check on the chain, never a source of amounts. It was
      // missing from this conversion until a round trip asked for it back, and a `null` here is
      // not a harmless omission — it is "this plan has no target", which is a different plan from
      // one that finishes by a date.
      pacing: _pacingOf(plan),
      // **The denominator's beginning.** A plan measured from its first mark reads a stalled plan
      // begun three weeks ago as a brilliant streak, which is the opposite of the question the plan
      // screen asks.
      startsOn: plan.startDay == null ? null : dayOf(plan.startDay!.midnight),
    );
  }

  /// The `when`s a recurrence rule fires on — **one row each**, which is the same statement
  /// written out. A set of weekdays is a set of afternoons, not a rule with a list in it.
  static List<model.When> firingsOf(RecurrenceRule rule) => switch (rule) {
    DailyRule() => <model.When>[const model.AnyDay()],
    WeekdayRule(:final weekdays) => [
      for (final day in weekdays.toList()..sort()) model.OnWeekday(day),
    ],
    DayOfMonthRule(:final days) => [
      for (final day in days.toList()..sort()) model.OnDayOfMonth(day),
    ],
    HebrewDayRule(:final day, :final month) => [
      model.OnHebrewDay(day, month: month),
    ],
    OrRule() || AndRule() || NotRule() => throw StateError(
      'a boolean tree of rules is not a row: ${rule.runtimeType}',
    ),
  };

  /// A row's condition as the package's (`WhenRow.toModel`), which is the one place the five
  /// kinds of "when" are spelled out.
  static model.When? _whenOf(WhenRow row) => row.toModel();

  /// A moment as the package's day. The app works in local midnights, the package in
  /// ordinals, and `Day` is the one place that translation lives.
  static model.Day dayOf(DateTime moment) => model.Day(Day.of(moment).ordinal);

  static model.Pacing _pacingOf(LearningPlan plan) => switch (plan.pacing) {
    AmountPerDay(:final unitsPerDay) => model.AmountPerDay(unitsPerDay),
    FinishBy(:final finishDay) => model.FinishBy(model.Day(finishDay.ordinal)),
  };

  static model.Spillover _spilloverOf(LearningPlan plan) =>
      switch (plan.spillover) {
        SpilloverMode.ignore => model.Spillover.ignore,
        SpilloverMode.catchUp => model.Spillover.catchUp,
        SpilloverMode.slide => model.Spillover.slide,
      };

  /// The boundary name that speaks for [step] or, failing that, for [plan] — and only when
  /// this build can actually read it.
  ///
  /// The step answers first, because a boundary is a fact about *that sefer's* pagination:
  /// in a chain of three, "finish the perek" may be right for the masechta the learner is
  /// in and wrong for the one after it.
  static String? _boundaryOf(
    PlanItem? step,
    LearningPlan plan,
    Catalog catalog,
    PerekMap? Function(String nodeId)? perakim,
  ) {
    final name = step?.until ?? plan.until;
    if (name == null || name != PlanToModel.perekBoundary) return null;
    final nodeId = step?.nodeId;
    if (nodeId == null || perakim?.call(nodeId) == null) return null;
    return name;
  }

  /// A step's scope, or — for a plan with no steps — the one its assignment names.
  static model.ItemScope _scopeOf(
    PlanItem? step,
    LearningPlan plan,
    Catalog catalog,
  ) {
    if (step != null && step.isReview) {
      return model.ReviewScope(
        ofPlanId: step.reviewOf!,
        windows: step.windows,
      );
    }
    final nodeId = step?.nodeId ?? _firstAssignmentTarget(plan);
    if (nodeId == null) {
      throw StateError('a plan that names no sefer has no scope');
    }
    final node = catalog.byId(nodeId);
    if (node == null) throw StateError('no such sefer in the catalog: $nodeId');
    // The app's printed numbers become the package's 1-based indices: printed `unitOffset`
    // is index 1, so the shift is the offset minus one — and the **last** printed unit is
    // therefore index `unitCount`, not `unitCount + offset`.
    final offset = node.unitOffset - 1;
    int? shift(int? unit) => unit == null ? null : unit - offset;
    return model.NodeScope(
      seferId: nodeId,
      startUnit: shift(step?.startUnit) ?? 1,
      endUnit: shift(step?.endUnit) ?? node.unitCount,
      wraps: step?.wrapsRange ?? false,
    );
  }

  /// Whether this plan names a sefer the package can make a **scope** of — the question a
  /// reader asks before trusting a conversion, because the two wrong answers are opposite.
  ///
  /// Three ways to have no scope, and all three mean the same thing to a reader: the plan is a
  /// rate the user stated, and the app's own table answers it.
  ///
  /// * **a sefer this build cannot see.** A catalog that has not loaded resolves no node, and a
  ///   plan full of dapim would then look finished rather than unreadable. "Has items" is not
  ///   "readable."
  /// * **a sefer with no units.** A target can be set on a *category* — "finish Kol HaTorah Kula
  ///   by 2027" — and a category has no page to put a rate on. Its `unitCount` is 0, so a scope
  ///   built from it would be empty, and an empty scope reads as *finished*, which would answer
  ///   `0` for a target that is the whole point of a plan.
  /// * **no steps and no sefer named.**
  static bool hasScope(LearningPlan plan, Catalog catalog) {
    bool usable(CatalogNode? node) => node != null && node.unitCount > 0;
    if (plan.items.isEmpty) {
      final target = _firstAssignmentTarget(plan);
      return target != null && usable(catalog.byId(target));
    }
    for (final item in plan.items) {
      if (item.isReview) continue;
      if (!usable(catalog.byId(item.nodeId))) return false;
    }
    return true;
  }

  /// A printed unit number as the package's 1-based index.
  ///
  /// A sefer this build cannot see keeps its number: an absent map is an honest absence, and
  /// shifting by a guessed offset would be worse than not shifting at all.
  static int unitIndexOf(int printed, String nodeId, Catalog catalog) {
    final node = catalog.byId(nodeId);
    if (node == null || node.unitOffset <= 0) return printed;
    return printed - node.unitOffset + 1;
  }

  static String? _firstAssignmentTarget(LearningPlan plan) {
    for (final assignment in plan.assignments) {
      if (assignment.targetNodeId != null) return assignment.targetNodeId;
    }
    return null;
  }
}

/// The catalog's sefarim as the package needs them: unit counts, unit schemes and — where
/// this build has one — the grouping map a boundary amount reads.
class SeferIndexOf {
  SeferIndexOf._();

  static model.SeferIndex of(
    Catalog catalog, {
    PerekMap? Function(String nodeId)? perakim,
  }) => model.SeferIndex([
    for (final node in catalog.all)
      if (node.isLeaf && node.unitCount > 0)
        model.Sefer(
          id: node.id,
          name: node.name,
          unitName: _unitNameOf(node),
          unitCount: node.unitCount,
          groupingName: perakim?.call(node.id) == null
              ? null
              : PlanToModel.perekBoundary,
          grouping: _groupingOf(node, perakim?.call(node.id)),
        ),
  ]);

  /// The package's word for what one unit of [node] is.
  ///
  /// A unit the app does not name yet is `unit` rather than a guess: the package's `unitName`
  /// only ever decides which *coarser* unit a range can name (`daf` of an `amud`), and
  /// inventing "daf" for an unknown scheme would let a boundary answer for a sefer whose
  /// boundaries nobody defined.
  static String _unitNameOf(CatalogNode node) => switch (node.unitLabel) {
    UnitLabel.daf => 'daf',
    UnitLabel.amud => 'amud',
    UnitLabel.perek => 'perek',
    UnitLabel.siman => 'siman',
    UnitLabel.halacha => 'halacha',
    UnitLabel.page => 'page',
    null || UnitLabel.custom => 'unit',
  };

  /// The perek map as the package's grouping, or null when this build has none.
  ///
  /// Two refusals, and both are honest absences rather than errors: a map whose first perek
  /// does not begin where the sefer does cannot be a package `UnitMap` (it starts at index 1
  /// and ascends), and a map with one perek describes no boundary. Either way the plan asks
  /// its stated rate, which is what the app does when it cannot read the map.
  static model.UnitMap? _groupingOf(CatalogNode node, PerekMap? map) {
    if (map == null || map.starts.length < 2) return null;
    final offset = node.unitOffset - 1;
    final starts = [for (final start in map.starts) start - offset];
    if (starts.first != 1) return null;
    for (var i = 1; i < starts.length; i++) {
      if (starts[i] <= starts[i - 1]) return null;
    }
    return model.UnitMap(starts);
  }
}

/// The app's event log as the package's mark log (`comtai` #3, step 4).
class LogToModel {
  LogToModel._();

  /// [events] as a package [model.Log], in the app's own fold order.
  ///
  /// The order matters and is the app's, not the log's: `FoldLog.fold` reads events by
  /// `loggedAt` **then id**, and every "which one is the last word" rule in the model is the
  /// same fold. So `seq` is assigned here from the app's ordering, and the two cannot
  /// disagree about a unit that was ticked and un-ticked on the same day.
  ///
  /// [catalog] is needed for one thing and it is easy to miss: **the app stores a unit's
  /// printed number and the package counts indices**, so a sefer that begins at daf ב shifts
  /// every mark by one. A conversion without it would read every mark of such a sefer one
  /// unit early — the sort of error that answers plausibly and is wrong everywhere.
  static model.Log of(Iterable<LearningEvent> events, Catalog catalog) {
    final sorted = events.toList()
      ..sort((a, b) {
        final c = a.loggedAt.compareTo(b.loggedAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return model.Log([
      for (var i = 0; i < sorted.length; i++)
        markOf(sorted[i], seq: i, catalog: catalog),
    ]);
  }

  /// One event as one mark. [seq] is the event's place in the fold order.
  static model.Mark markOf(
    LearningEvent event, {
    required int seq,
    required Catalog catalog,
  }) => model.Mark(
        id: event.id,
        seq: seq,
        seferId: event.nodeId,
        unit: PlanToModel.unitIndexOf(event.unitIndex, event.nodeId, catalog),
        day: model.Day(Day.of(event.occurredAt).ordinal),
        kind: switch (event.action) {
          EventAction.done => model.MarkKind.done,
          EventAction.undone => model.MarkKind.undone,
          EventAction.reviewed => model.MarkKind.reviewed,
        },
        layers: event.layers,
        batchId: event.batchId,
        planId: event.planId,
      );
}
