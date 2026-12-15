import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';

/// **The conversion adoption step 3 needs, proved before it is adopted.**
///
/// `LearningPlan` is the app's representation of a plan and `model.Plan` is the package's.
/// They are not the same shape: the app keeps a plan's **firing** in `assignments` (a
/// recurrence rule) and its **amount** in `when` rows, while the package keeps both in one
/// table — a row says when it fires *and* how much. A port therefore has to say what a
/// firing rule becomes, row by row, and that is a thing to write down and check rather than
/// discover during the switch.
///
/// This file is that conversion, in the test until the app uses it. `plan_conversion_test`
/// compares the app's answer with the package's across the four firing rules the editor
/// offers, an amount override, a boundary, a chain and a review step — so the day the app
/// switches, the answer is already known to be the same one.
///
/// **What has no counterpart, and is therefore refused rather than approximated:** a rule
/// that is a boolean tree (`OrRule`, `AndRule`, `NotRule`). It cannot be one row, the
/// editors never offer it, and inventing rows for it would change which days fire without
/// telling anyone.
class PlanConversion {
  PlanConversion._();

  /// [plan] as the package's, or a [StateError] naming what cannot be converted.
  ///
  /// [catalog] is needed for the ranges: the app's `startUnit`/`endUnit` are the sefer's
  /// **printed** numbers and the package's are 1-based indices (`model_parity_test` pins
  /// that), so a range shifts by the sefer's own offset.
  static model.Plan of(LearningPlan plan, Catalog catalog) {
    final steps = plan.items.isEmpty
        ? <PlanItem?>[null]
        : plan.items.map<PlanItem?>((item) => item).toList();
    final rule = plan.assignments.isEmpty ? null : plan.assignments.first.rule;
    final firings = rule == null ? const <model.When>[] : firingsOf(rule);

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

      final itemId = step?.id ?? 'i1';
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
        for (final when in firings) {
          addRow(when, null);
        }
        continue;
      }

      // The plan's own table, and the step's where it has one (`R3`).
      final table = step != null && step.when.rows.isNotEmpty
          ? step.when.rows
          : plan.when.rows;
      for (final row in table) {
        addRow(
          _whenOf(row),
          model.CountAmount(row.amount),
          op: row.add ? model.RowOp.add : null,
        );
      }

      // Then the amount on the days the step falls back to the plan: its stated rate, or the
      // boundary (`R25`), which is not a count at all.
      final boundary = step?.until ?? plan.until;
      if (boundary != null) {
        for (final when in firings) {
          addRow(when, model.BoundaryAmount(boundary));
        }
      } else if (plan.unitsPerDay > 0) {
        for (final when in firings) {
          addRow(when, model.CountAmount(plan.unitsPerDay));
        }
      }
    }

    return model.Plan(
      id: plan.id,
      name: plan.name,
      items: [
        for (var i = 0; i < steps.length; i++)
          model.Item(
            id: steps[i]?.id ?? 'i1',
            label: steps[i]?.label,
            scope: _scopeOf(steps[i], plan, catalog),
            pacing: _pacingOf(plan),
          ),
      ],
      rows: rows,
      spillover: _spilloverOf(plan),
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

  static model.When _whenOf(WhenRow row) => switch (row.kind) {
    WhenKind.any => const model.AnyDay(),
    WhenKind.weekday => model.OnWeekday(row.weekday!),
    WhenKind.date => model.OnDate(_dayOf(row.date!)),
    // A range row in the app is two `DateTime`s at local midnight, and a day is an ordinal
    // — the same conversion the app does when it reads one back.
    WhenKind.range => model.OnRange(_dayOf(row.from!), _dayOf(row.to!)),
    WhenKind.dayType => model.OnDayKind(row.dayType!),
  };

  static model.Day _dayOf(DateTime moment) => model.Day(Day.of(moment).ordinal);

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

  /// A step's scope, or — for a plan with no steps — the one its assignment names.
  ///
  /// A review step is a [model.ReviewScope]; a node step's printed unit numbers are shifted
  /// to the package's 1-based indices.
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

  static String? _firstAssignmentTarget(LearningPlan plan) {
    for (final assignment in plan.assignments) {
      if (assignment.targetNodeId != null) return assignment.targetNodeId;
    }
    return null;
  }
}

/// The app's day as the package's.
model.Day toModelDay(Day day) => model.Day(day.ordinal);
