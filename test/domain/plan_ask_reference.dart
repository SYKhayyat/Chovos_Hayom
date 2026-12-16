import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_position.dart';
import 'package:chovos_hayom/domain/usecases/plan_run.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';

/// **The app's own answer to "how much does this plan ask today" — kept as the reference.**
///
/// This was `lib/domain/usecases/plan_ask.dart` until adoption step 5 handed the question to
/// the model package. It is not dead code and it is not a fallback: it is the specification the
/// package is held to. `plan_ask_test` is written against it (48 cases), `amount_parity_test`
/// compares it with the package day by day, and `model_parity_test` compares it with the
/// package's `askFor`.
///
/// **What it is not any more:** anything the app runs. `lib/` has one implementation of this
/// arithmetic — the package's — and a reader that wants the number asks `PlanAsks.amountFor`.
///
/// **What a plan asks for on a day, when answering it needs the log** (`R25`).
///
/// [DayAmount] answers from the plan alone, and that is right for most plans: a
/// rate is a statement a plan makes about itself. A **boundary** amount is not —
/// "the rest of the perek" has no value until someone knows where the learner has
/// reached, and the answer changes every day the plan runs. That number can only
/// be read by a caller holding the log, and this is that caller's door.
///
/// **It is the same door [DayAmount.of] is, plus one input.** With no boundary the
/// answer is identical, deliberately: a second way to compute a day's amount would
/// be a second thing to keep true. So this decides nothing on its own — it hands
/// [DayAmount.of] a base amount that caller could not have known
/// (`DayAmount.of(plan, info, base: …)`), and the plan's own table still says
/// whether the base is what speaks on this day (`R3`: a named date or a weekday row
/// wins over it, and `add` rows adjust it).
///
/// **The position is read from before the day being asked about** (`R26`): a unit
/// marked today does not count as done *for this question*, or the ask would shrink
/// as the user ticks it. [PlanRunProgress.unitOn] carries that reading and the wrap rule
/// with it, so the boundary does not re-derive either.


class PlanAskReference {
  const PlanAskReference._();

  /// The boundary name the catalog's perek map speaks for, from the one place that names it.
  static const perek = PlanToModel.perekBoundary;

  /// The units [item] calls for on the day [info] describes.
  ///
  /// **The item answers first (`R3`), and the plan is the fallback.** A row on the item is a
  /// statement about that item, made by the person who wrote it, and it must not be overruled by
  /// the plan's ordinary table — that is what lets one sefer in a chain keep its own pace without
  /// renaming the plan. An item that has said nothing inherits the plan's table, and a plan that
  /// has said nothing asks [LearningPlan.unitsPerDay].
  ///
  /// **A review step never inherits the plan's rate.** `R21` gives a derived scope its amount as
  /// *the set* — the units whose last mark is old enough — and that needs the log, which is not in
  /// this function's hands by design. `ReviewDue.of(...).length` is the answer, at the call site
  /// that has the fold.
  static int forItem(
    PlanItem item,
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
    int? base,
  }) {
    if (item.isReview) return 0;
    // The plan's own table, **not** a sum over its items: an item asking what to fall back on is
    // not a question a sum can answer — that would be the item calling itself.
    final fallback = DayAmount.of(plan, info, dayTypes: dayTypes, base: base);
    return item.when.rows.isEmpty
        ? fallback
        : item.when.amountFor(info.day, dayTypes, fallback: fallback);
  }

  /// The units [plan] calls for on [day], given [fold].
  ///
  /// [perakim] answers "where do this sefer's perakim begin" for a node id, and is
  /// **null when nobody has the table**: then a boundary plan asks its stated rate,
  /// exactly as a sefer without a map does. The alternatives are worse in every
  /// case — throwing would refuse a day's screen over a missing data file, and `0`
  /// would say the plan asks nothing, which is a claim about the learner rather
  /// than about the data.
  static int amountFor({
    required LearningPlan plan,
    required Day day,
    required DayInfo info,
    required Catalog catalog,
    required LogFold fold,
    PerekMap? Function(String nodeId)? perakim,
    Set<String> dayTypes = const {},
  }) {
    // **A plan with no steps is its own table**, and that is the only case the
    // position cannot improve on — so it is also the cheap path, taken without
    // reading the log at all.
    if (plan.items.isEmpty && plan.until == null) {
      return DayAmount.of(plan, info, dayTypes: dayTypes);
    }
    // **From before [day]** is what we ask for: [PlanProgress.positionOn] treats a
    // unit marked on the day as not yet done (`R26`). Read once, and used for all
    // three decisions — which step is in hand, which boundary speaks, and where in
    // that boundary the learner is.
    final position = PlanProgress.positionOn(plan, catalog, fold, day);
    final boundary = _boundaryOf(plan, position);
    final base = boundary == null
        ? null
        : _boundaryBase(
            plan: plan,
            position: position,
            catalog: catalog,
            perakim: perakim,
            boundary: boundary,
          );
    // **The step in hand answers first, and the plan is the fallback** (`R3`).
    //
    // This is the difference the adoption is closing. `DayAmount.of` reads the plan's
    // *own* table, which is right for a plan with one ordered step and wrong for one
    // whose step has said something different — a chain of three sefarim where the
    // second works faster, or a step that rests on Fridays. The ledger has always
    // ticked the step in hand (`DayAmount.forItem`), so a solver reading the plan's
    // rate was measuring a number the learner was never asked for.
    final index = position.itemIndex;
    if (index < 0 || index >= plan.items.length) {
      return DayAmount.of(plan, info, dayTypes: dayTypes, base: base);
    }
    final item = plan.items[index];
    // **A review step in hand does not answer for the plan.** What it asks is the set
    // the log says is due (`R21`), which the ledger reads per unit; the plan's own
    // learning continues beside it, and a calendar cell that showed 0 because the
    // review is what comes next would hide the day's work.
    if (item.isReview) {
      return DayAmount.of(plan, info, dayTypes: dayTypes, base: base);
    }
    return forItem(item, plan, info, dayTypes: dayTypes, base: base);
  }

  /// **Which step's boundary speaks, or none** (`R25`).
  ///
  /// The step in hand answers first, because a boundary is a fact about *that
  /// sefer's* pagination: in a chain of three, "finish the perek" may be exactly
  /// right for the masechta the user is in and wrong for the one after it, and a
  /// plan-wide flag cannot say it about one step and not another. A step that says
  /// nothing inherits the plan's own boundary, and a plan that says nothing has
  /// none — which is the ordinary case, a rate.
  static String? _boundaryOf(LearningPlan plan, PlanPosition position) {
    final index = position.itemIndex;
    if (index >= 0 && index < plan.items.length) {
      final own = plan.items[index].until;
      if (own != null) return own;
    }
    return plan.until;
  }

  /// The base amount a boundary plan means on [day], or [LearningPlan.unitsPerDay]
  /// where the boundary cannot be read.
  ///
  /// **One position, the app's own.** [PlanProgress.positionOn] is what the plan
  /// screen and the targets section already read, so a boundary cannot disagree with
  /// them about which sefer the learner is on — and it honours
  /// [LearningPlan.flowsToNextItem] and the wrap rule without restating either.
  ///
  /// Three answers, each with its reason:
  ///
  /// * **A position with a map** — the rest of its perek, clamped to the item's range
  ///   (`R26`) and never clamped when the range wraps, because a wrapping range has
  ///   no end (`R6`).
  /// * **A position with no map** (or a boundary name this build cannot read) — the
  ///   plan's stated rate. A boundary is a promise about the learner; a missing map
  ///   is a fact about the data, and the wrong answer to give the first is "nothing".
  /// * **No position at all** — `0` when the plan has a scope and has finished it, and
  ///   the rate when it has no scope to be finished with (a plan with no sefer is
  ///   undescribed, not done).
  static int _boundaryBase({
    required LearningPlan plan,
    required PlanPosition position,
    required Catalog catalog,
    required PerekMap? Function(String nodeId)? perakim,
    required String boundary,
  }) {
    final nodeId = position.unitNodeId ?? position.nodeId;
    final from = position.unitIndex;
    if (nodeId == null || from == null) {
      // Nothing owed, or nothing *readable*. Distinguished because only the first is
      // an answer: a plan that has finished its sefer asks nothing, while a plan whose
      // sefer this build cannot see has not been read at all.
      //
      // **"Has items" is not the same as "readable".** A catalog that has not loaded
      // resolves no node, so a plan full of dapim would otherwise look finished — and
      // `0` is the one answer this design refuses, because it tells the learner he owes
      // nothing. Asking the catalog settles it: a sefer it knows, with nothing owing,
      // is finished; one it does not know leaves the rate standing.
      final readable =
          plan.items.any((i) => catalog.byId(i.nodeId) != null) ||
          plan.assignments.any(
            (a) =>
                a.targetNodeId != null &&
                catalog.byId(a.targetNodeId!) != null,
          );
      return readable ? 0 : plan.unitsPerDay;
    }
    final map = perakim?.call(nodeId);
    if (map == null || boundary != perek) return plan.unitsPerDay;
    final left = map.remainingFrom(from);
    // In the sefer but outside its map. The loader refuses a map that does not cover
    // its sefer rather than clamping one (`F2`), so this is a disagreement to leave
    // visible, not to paper over.
    if (left == null) return plan.unitsPerDay;
    if (position.itemIndex < 0) return left;
    final range = PlanRange.rangesOf(plan, catalog)[position.itemIndex];
    if (range == null || range.wraps) return left;
    // **Never more than the item's range has left** (`R26`), which matters when the
    // range was narrowed to part of a perek.
    final inRange = range.last - from + 1;
    return left <= inRange ? left : inRange;
  }
}
