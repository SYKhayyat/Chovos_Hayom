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
/// firing rule becomes, row by row, and that is a thing to write down and check rather
/// than discover during the switch.
///
/// This file is that conversion, in the test until the app uses it. `plan_conversion`
/// compares the app's answer with the package's across the four firing rules the editor
/// offers, an amount override, and a boundary — so the day the app switches, the answer is
/// already known to be the same one.
///
/// **What has no counterpart, and is therefore refused rather than approximated:**
///
/// * `OrRule` and `AndRule` — a rule that is a boolean tree of other rules cannot be one
///   row. The editors never offer them (see `_RuleKind`), so a plan carrying one is a file
///   written by an older version or by hand; refusing it says so, and inventing a row for
///   it would change which days fire without telling anyone.
/// * A **chain** (`items.length > 1`): the package's chain rule is "an item does not ask
///   until the one before it is finished", and the app's `flowsToNextItem` is a second
///   question on top. One step at a time.
class PlanConversion {
  PlanConversion._();

  /// [plan] as the package's, or a [StateError] naming what cannot be converted.
  ///
  /// [catalog] is only needed for the ranges: the app's `startUnit`/`endUnit` are the
  /// sefer's **printed** numbers and the package's are 1-based indices (`model_parity_test`
  /// pins that), so a range shifts by the sefer's own offset.
  static model.Plan of(LearningPlan plan, Catalog catalog) {
    if (plan.items.length > 1) {
      throw StateError('a chain is not converted here yet: ${plan.items.length} items');
    }
    final item = plan.items.isEmpty ? null : plan.items.first;
    if (item != null && item.isReview) {
      throw StateError('a review step is a derived scope, not a row table');
    }

    final itemId = item?.id ?? 'i1';
    final rows = <model.Row>[];
    var rowNumber = 0;

    /// One row per (day the plan fires on, amount it asks).
    void addRow(model.When when, int? amount, {model.RowOp op = model.RowOp.set}) {
      rows.add(
        model.Row(
          id: 'r${rowNumber++}',
          itemId: itemId,
          when: when,
          op: op,
          from: const model.Day(0),
          amount: amount == null ? null : model.CountAmount(amount),
        ),
      );
    }

    /// The `when`s a rule fires on. A set of weekdays or of month-days becomes one row
    /// each, which is the same statement written out.
    List<model.When> firingsOf(RecurrenceRule rule) => switch (rule) {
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

    final rule = plan.assignments.isEmpty ? null : plan.assignments.first.rule;
    // **A plan with no rule never fires**, which the package spells as no rows at all.
    if (rule != null) {
      // The plan's own table first: a `set` row for a day it names, an `add` row on top.
      // Its fallback is [LearningPlan.unitsPerDay], which is exactly the rate.
      for (final row in plan.when.rows) {
        addRow(
          _whenOf(row),
          row.amount,
          op: row.add ? model.RowOp.add : model.RowOp.set,
        );
      }
      // And a base row per firing day, so the plan asks its rate on every day it fires.
      // A step's own table replaces the plan's, per `DayAmount.forItem`.
      final table = item != null && item.when.rows.isNotEmpty
          ? item.when.rows
          : plan.when.rows;
      final base = item != null && item.until != null || plan.until != null
          ? null // a boundary is the amount; the base row would be a second answer
          : plan.unitsPerDay;
      if (base != null) {
        if (table.isEmpty) {
          for (final when in firingsOf(rule)) {
            addRow(when, base);
          }
        } else {
          // The step has said what it asks on some days; on the others it falls back to
          // the rate — which a row cannot say, so those days get the rate explicitly.
          for (final when in firingsOf(rule)) {
            addRow(when, base);
          }
        }
      } else {
        final boundary = item?.until ?? plan.until;
        if (boundary != null) {
          for (final when in firingsOf(rule)) {
            rows.add(
              model.Row(
                id: 'r${rowNumber++}',
                itemId: itemId,
                when: when,
                op: model.RowOp.set,
                from: const model.Day(0),
                amount: model.BoundaryAmount(boundary),
              ),
            );
          }
        }
      }
    }

    return model.Plan(
      id: plan.id,
      name: plan.name,
      items: [
        model.Item(
          id: itemId,
          label: item?.label,
          scope: _scopeOf(item, plan, catalog),
          pacing: switch (plan.pacing) {
            AmountPerDay(:final unitsPerDay) => model.AmountPerDay(unitsPerDay),
            FinishBy(:final finishDay) => model.FinishBy(
              model.Day(finishDay.ordinal),
            ),
          },
        ),
      ],
      rows: rows,
      spillover: switch (plan.spillover) {
        SpilloverMode.ignore => model.Spillover.ignore,
        SpilloverMode.catchUp => model.Spillover.catchUp,
        SpilloverMode.slide => model.Spillover.slide,
      },
    );
  }

  static model.When _whenOf(WhenRow row) => switch (row.kind) {
    WhenKind.any => const model.AnyDay(),
    WhenKind.weekday => model.OnWeekday(row.weekday!),
    WhenKind.date => model.OnDate(model.Day(row.date!.millisecondsSinceEpoch ~/ 86400000)),
    WhenKind.range => model.OnRange(
      model.Day(row.from!.millisecondsSinceEpoch ~/ 86400000),
      model.Day(row.to!.millisecondsSinceEpoch ~/ 86400000),
    ),
    WhenKind.dayType => model.OnDayKind(row.dayType!),
  };

  /// A step's scope, with the app's printed unit numbers shifted to the package's indices.
  static model.ItemScope _scopeOf(
    PlanItem? item,
    LearningPlan plan,
    Catalog catalog,
  ) {
    final nodeId = item?.nodeId ?? _firstAssignmentTarget(plan);
    if (nodeId == null) {
      throw StateError('a plan that names no sefer has no scope');
    }
    final node = catalog.byId(nodeId);
    if (node == null) throw StateError('no such sefer in the catalog: $nodeId');
    // The app's units are the sefer's printed numbers; the package's start at 1.
    final offset = node.unitOffset - 1;
    int? shift(int? unit) => unit == null ? null : unit - offset;
    final start = shift(item?.startUnit) ?? 1;
    final end = shift(item?.endUnit) ?? node.unitCount + offset;
    return model.NodeScope(
      seferId: nodeId,
      startUnit: start,
      endUnit: end,
      wraps: item?.wrapsRange ?? false,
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
