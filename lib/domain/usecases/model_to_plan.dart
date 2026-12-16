import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../entities/catalog.dart';
import 'item_when.dart';
import 'learning_plan.dart';
import 'plan_to_model.dart';
import 'recurrence.dart';

/// **The package's plan as the app's own** — the way back (`comtai` #3, step 9a).
///
/// `PlanToModel` says what a `LearningPlan` becomes as a `model.Plan`, and it is the
/// direction every reader now goes through. This is the direction adoption needs: if the
/// app is one day going to *hold* a `model.Plan` instead of a `LearningPlan`, the two must
/// be proved to carry the same information, and the proof is a plan that goes out and comes
/// back asking the same thing every day.
///
/// It is **not** a symmetric pair, and the asymmetry is the finding rather than a defect:
///
/// * the package keeps a plan's firing and its amount in **one row**; the app keeps firing
///   in `assignments` and amount in `when`. So the way back recovers the firing as the union
///   of the rows' conditions — one rule, or an `OrRule` of them — and the amounts as rows.
/// * a **day-of-month** or **Hebrew-day** row is an amount the app's table cannot hold (its
///   `WhenKind` has no such member). It *is* a firing the app can hold, so a row whose amount
///   is the plan's ordinary rate travels as a rule and the rate answers it. A row whose amount
///   differs is refused by name, because writing the base rate there would be a different plan.
/// * an item's own `AmountPerDay` pacing is **inert by ruling** (`R8`: a target never sets an
///   amount), so it is dropped here as it is dropped there.
/// * a `CycleScope` has no home: the app's cycle screens are not plan items, and its
///   `PlanItem` has no field for "the unit the calendar says". Refused by name.
class PlanFromModel {
  PlanFromModel._();

  /// [plan] as a [LearningPlan], or a `StateError` naming what the app cannot hold.
  ///
  /// [catalog] is needed for the range arithmetic: the package counts units from 1 and the
  /// app counts a sefer's **printed** units, so every range shifts by the sefer's offset —
  /// the exact inverse of `PlanToModel._scopeOf`, and of `PlanToModel.unitIndexOf`.
  static LearningPlan of(model.Plan plan, Catalog catalog) {
    final rows = <String, List<model.Row>>{};
    for (final row in plan.rows) {
      (rows[row.itemId] ??= <model.Row>[]).add(row);
    }

    // **The plan's ordinary rate is a row, not the pacing.** In the app `unitsPerDay` is what an
    // unremarkable day asks and `pacing` is only the target, so the way back reads the rate from
    // the rows that answer every day — the `any` rows — and falls back to the counts of rows whose
    // condition the app's table cannot hold (a Hebrew day, a day of the month), which is the one
    // shape where the app's "rate + firing rule" is the only home for an amount. No rows at all
    // means the plan states no rate, and `0` is the honest answer: the app writes no base row for
    // a plan that has none, which is the same plan.
    final rate = _rateOf(plan);

    final items = <PlanItem>[];
    final movedOff = <PlanOverride>[];
    for (final item in plan.items) {
      final itemRows = rows[item.id] ?? const <model.Row>[];
      final read = _tableOf(itemRows, rate: rate);
      for (final window in read.$2) {
        movedOff.add(window);
      }
      items.add(_itemOf(item, read.$1, catalog, rate: rate));
    }

    return LearningPlan(
      id: plan.id,
      name: plan.name,
      unitsPerDay: rate,
      until: _boundaryOf(plan, items),
      when: WhenTable.empty,
      spillover: switch (plan.spillover) {
        model.Spillover.ignore => SpilloverMode.ignore,
        model.Spillover.catchUp => SpilloverMode.catchUp,
        model.Spillover.slide => SpilloverMode.slide,
      },
      items: items,
      flowsToNextItem: _flows(plan, rows),
      startDay: plan.startsOn == null ? null : Day.of(plan.startsOn!.date),
      pacing: switch (plan.pacing) {
        model.AmountPerDay(:final units) => AmountPerDay(units),
        model.FinishBy(:final day) => FinishBy(Day.of(day.date)),
        null => AmountPerDay(rate),
      },
      assignments: _assignmentsOf(plan, rate),
      overrides: movedOff,
    );
  }

  static PlanItem _itemOf(
    model.Item item,
    WhenTable table,
    Catalog catalog, {
    required int rate,
  }) => switch (item.scope) {
      model.ReviewScope(:final ofPlanId, :final windows) => PlanItem.review(
        id: item.id,
        ofPlanId: ofPlanId,
        windows: windows,
        label: item.label,
        when: table,
      ),
      model.NodeScope(
        :final seferId,
        :final startUnit,
        :final endUnit,
        :final wraps,
      ) =>
        _nodeItemOf(
          item,
          catalog: catalog,
          seferId: seferId,
          startUnit: startUnit,
          endUnit: endUnit,
          wraps: wraps,
          table: table,
        ),
      model.CycleScope(:final cycleId) => throw StateError(
        'a plan item on cycle "$cycleId" has no form in the app: a cycle\'s unit '
        'comes from the calendar, and `PlanItem` has no field for it',
      ),
  };

  static PlanItem _nodeItemOf(
    model.Item item, {
    required Catalog catalog,
    required String seferId,
    required int startUnit,
    required int? endUnit,
    required bool wraps,
    required WhenTable table,
  }) {
    final node = catalog.byId(seferId);
    if (node == null) {
      throw StateError('no such sefer in the catalog: $seferId');
    }
    // The package's 1-based index becomes the app's printed number — the inverse of
    // `PlanToModel._scopeOf`, where printed `unitOffset` is index 1.
    final offset = node.unitOffset - 1;
    int printed(int unit) => unit + offset;
    // **An end that reaches the sefer's own last unit is no end at all.** The conversion out
    // writes the count for a null `endUnit`, so reading the count back as a number would turn
    // every open-ended step into a closed one — and the two differ in what `PlanProgress`
    // reports as well as in what wraps.
    final isWholeSefer = endUnit == null || endUnit >= node.unitCount;
    return PlanItem(
      id: item.id,
      nodeId: seferId,
      label: item.label,
      startUnit: startUnit <= 1 ? null : printed(startUnit),
      endUnit: isWholeSefer ? null : printed(endUnit),
      wrapsRange: wraps,
      when: table,
      finishBy: switch (item.pacing) {
        model.FinishBy(:final day) => Day.of(day.date),
        _ => null,
      },
    );
  }

  /// The app's table for one step, from the package's rows.
  ///
  /// A row whose amount the app's `WhenKind` cannot name is refused unless it carries the
  /// plan's ordinary rate — the one case where a rule and the rate say the same thing.
  static (WhenTable, List<PlanOverride>) _tableOf(
    List<model.Row> rows, {
    required int rate,
  }) {
    final out = <WhenRow>[];
    final movedOff = <PlanOverride>[];
    // The `any` row that supplied the rate is the plan's base, and the way out writes that base
    // from `unitsPerDay` — so keeping it here as well would be the same statement twice.
    final base = rate > 0 &&
            rows.any(
              (row) =>
                  row.when is model.AnyDay &&
                  row.op == model.RowOp.set &&
                  row.amount is model.CountAmount &&
                  (row.amount! as model.CountAmount).units == rate,
            )
        ? rate
        : 0;
    var droppedBase = false;
    for (final row in rows) {
      final kind = _kindOf(row.when);
      final amount = _amountOf(row.amount);
      if (row.amount is model.BoundaryAmount) {
        // A boundary is the item's base, kept by `_boundaryOf` — not a table row (`R25`), and
        // not an override: a boundary asks *the rest of the perek*, which is an amount.
        continue;
      }
      if (!droppedBase &&
          kind != null &&
          kind.$1 == WhenKind.any &&
          row.op == model.RowOp.set &&
          base > 0 &&
          amount == base) {
        droppedBase = true;
        continue;
      }
      if (kind == null) {
        // A day-of-month or Hebrew-day condition: expressible as *when*, not as *how much*.
        if (row.amount == null) continue;
        if (amount == null) {
          throw StateError(
            'row ${row.id} has a boundary amount on a condition the app cannot put in a '
            'table; it would become the plan rate',
          );
        }
        if (amount != rate) {
          throw StateError(
            'row ${row.id} asks $amount on a condition the app can only state as a rule, so '
            'the plan\'s own rate ($rate) would answer it instead',
          );
        }
        continue;
      }
      if (amount == null) {
        // **A row that asks for no unit is an override window** — the app's `PlanOverride`,
        // which is a run of days an assignment does not fire on. A table row always carries
        // an amount, so this cannot go in the table; it goes where the app keeps it.
        if (kind.$1 == WhenKind.range && kind.$2 != null && kind.$3 != null) {
          movedOff.add(
            PlanOverride(
              assignmentId: _assignmentId,
              from: Day.of(kind.$2!),
              to: Day.of(kind.$3!),
            ),
          );
        }
        continue;
      }
      out.add(
        WhenRow(
          kind: kind.$1,
          amount: amount,
          date: kind.$2,
          from: kind.$2,
          to: kind.$3,
          weekday: kind.$4,
          dayType: kind.$5,
          add: row.op == model.RowOp.add,
        ),
      );
    }
    return (out.isEmpty ? WhenTable.empty : WhenTable(out), movedOff);
  }

  /// `(kind, from-or-date, to, weekday, dayType)` — the shape `WhenRow` wants, or null for
  /// a condition the app's table has no kind for.
  static (WhenKind, DateTime?, DateTime?, int?, String?)? _kindOf(
    model.When when,
  ) => switch (when) {
    model.AnyDay() => (WhenKind.any, null, null, null, null),
    model.OnWeekday(:final weekday) => (
      WhenKind.weekday,
      null,
      null,
      weekday,
      null,
    ),
    model.OnDate(:final day) => (WhenKind.date, day.date, null, null, null),
    model.OnRange(:final from, :final to) => (
      WhenKind.range,
      from.date,
      to.date,
      null,
      null,
    ),
    model.OnDayKind(:final kindId) => (WhenKind.dayType, null, null, null, kindId),
    model.OnDayOfMonth() || model.OnHebrewDay() => null,
  };

  static int? _amountOf(model.Amount? amount) => switch (amount) {
    null => null,
    model.CountAmount(:final units) => units,
    model.BoundaryAmount() => null,
  };

  /// The plan's boundary, if every work step asks one.
  ///
  /// A boundary is the plan's **base** in the app (`R25`) and an amount on a row in the
  /// package, so a plan whose steps all ask the same boundary can state it once; one whose
  /// steps differ has no single field and is left to its step rows, which is what the app's
  /// step-level `until` already says.
  static String? _boundaryOf(model.Plan plan, List<PlanItem> items) {
    String? found;
    for (final row in plan.rows) {
      switch (row.amount) {
        case model.BoundaryAmount(:final boundary):
          if (found != null && found != boundary) return null;
          found = boundary;
        default:
          continue;
      }
    }
    return found == PlanToModel.perekBoundary ? found : null;
  }

  /// Whether finishing one step moves to the next.
  ///
  /// The package's chain rule is built in — "an item does not ask until the one before it is
  /// finished" — so the app's flag is recovered from the rows: a second work step with any
  /// rows of its own is a step the plan reaches, and one with none is a step the way out
  /// deliberately left unreachable (which is how the app writes `flowsToNextItem: false`).
  static bool _flows(model.Plan plan, Map<String, List<model.Row>> rows) {
    final work = [
      for (final item in plan.items)
        if (item.scope is model.NodeScope) item,
    ];
    if (work.length < 2) return false;
    for (final item in work.skip(1)) {
      if ((rows[item.id] ?? const []).isNotEmpty) return true;
    }
    return false;
  }

  /// The firing, as the app keeps it: one rule, or the union of the conditions a rule must say.
  ///
  /// **The table already says when a row applies**, so the firing rule's job is only to say on
  /// which days the plan's *base rate* is in play — and the way out emits that base once per
  /// firing. Two shapes follow from that, and they are the whole of it:
  ///
  /// * a plan whose amounts all sit in conditions the app's table can hold fires **every day**
  ///   (`DailyRule`), because the table is what decides which days speak. `unitsPerDay` is `0`
  ///   when no row answers every day, so no base row is emitted at all.
  /// * a plan with a **day-of-month or Hebrew-day** amount fires on exactly those conditions:
  ///   the app cannot put them in a table, so they become the rule and the rate answers them.
  static List<PlanAssignment> _assignmentsOf(model.Plan plan, int rate) {
    final own = <String, RecurrenceRule>{};
    for (final row in plan.rows) {
      if (_kindOf(row.when) != null) continue;
      final rule = _ruleOf(row.when);
      if (rule == null) continue;
      own[_ruleKey(rule)] = rule;
    }
    if (own.isEmpty && plan.rows.isEmpty) return const [];
    final rules = own.values.toList();
    final rule = rules.length == 1 ? rules.first : const DailyRule();
    return [
      PlanAssignment(
        id: _assignmentId,
        rule: rule,
        targetNodeId: _firstSeferOf(plan),
        unitsPerFiring: rate,
      ),
    ];
  }

  /// The rate an ordinary asking day asks, as the rows state it.
  static int _rateOf(model.Plan plan) {
    final everyDay = <int>{};
    final unholdable = <int>{};
    for (final row in plan.rows) {
      final units = switch (row.amount) {
        model.CountAmount(:final units) => units,
        _ => null,
      };
      if (units == null || row.op != model.RowOp.set) continue;
      if (row.when is model.AnyDay) {
        everyDay.add(units);
      } else if (_kindOf(row.when) == null) {
        unholdable.add(units);
      }
    }
    if (everyDay.length == 1) return everyDay.single;
    if (everyDay.isEmpty && unholdable.length == 1) return unholdable.single;
    return 0;
  }

  /// The id the way back gives its one assignment, because an override has to name one.
  static const String _assignmentId = 'a';

  static String? _firstSeferOf(model.Plan plan) {
    for (final item in plan.items) {
      if (item.scope case model.NodeScope(:final seferId)) return seferId;
    }
    return null;
  }

  /// One row's condition as a firing rule, or null when it is not a condition a rule can say
  /// (a range of dates is a table row, not a recurrence).
  static RecurrenceRule? _ruleOf(model.When when) => switch (when) {
    model.AnyDay() => const DailyRule(),
    model.OnWeekday(:final weekday) => WeekdayRule(weekdays: {weekday}),
    model.OnDayOfMonth(:final dayOfMonth) =>
      DayOfMonthRule(days: {dayOfMonth}),
    model.OnHebrewDay(:final day, :final month) =>
      HebrewDayRule(day: day, month: month),
    model.OnDate() || model.OnRange() || model.OnDayKind() => null,
  };

  /// A rule's own text, so two rows saying the same thing are one condition — the rules
  /// compare by structure, and `OrRule` of a set of identical rules would fire identically
  /// but say something the app never wrote.
  static String _ruleKey(RecurrenceRule rule) => rule.toJson().toString();
}
