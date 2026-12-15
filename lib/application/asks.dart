import 'package:chovos_model/chovos_model.dart' as model;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../core/planner_dates.dart';
import '../domain/entities/catalog.dart';
import '../domain/entities/perek_map.dart';
import '../domain/usecases/day_amount.dart';
import '../domain/usecases/fold_log.dart';
import '../domain/usecases/learning_plan.dart';
import '../domain/usecases/plan_ask.dart';
import '../domain/usecases/plan_position.dart';
import '../domain/usecases/plan_to_model.dart';
import 'day_kinds.dart';
import 'perakim.dart';
import 'providers.dart';

/// **One door for "how much does this plan ask today", for readers that display a
/// number.**
///
/// [DayAmount.of] answers from the plan alone; [PlanAsk] answers from the plan *and
/// the log* (`R25`: a boundary amount has no value until someone knows where the
/// learner has reached). Every reader that shows an amount needs the second, and the
/// failure this type exists to prevent is a reader that means well and calls the
/// first — a calendar cell saying "7 a day" beside a day sheet offering nine dapim.
/// A screen that asks this object cannot be the one that disagrees.
///
/// **What it is not.** It decides nothing about *when* a plan fires: a plan's
/// assignments are the caller's filter, because "is this plan on today at all" is a
/// different question from "how much does it ask" and the calendar already answers
/// the first (`PlannerSchedule.assignmentsOn`). It also does not replace the
/// solvers — `Recompute`, `PlanRate` and `PlanTargets` still read their own inputs,
/// and giving them this object is step 9's work rather than this type's.
class PlanAsks {
  const PlanAsks({
    required this.catalog,
    required this.fold,
    required this.dayTypes,
    this.perakim,
    this.logLoaded = true,
    required this.log,
    required this.sefers,
  });

  /// **How many units [plan] wants on [day], with the log in hand.** The one method
  /// a display reader needs; the day sheet's ledger asks the same question through
  /// [PlanAsk] directly, because it needs the rows as well as the number.
  final Catalog catalog;
  final LogFold fold;

  /// Which kinds of day cover a date (`R15`) — the profile's own answer, never a
  /// guess the model makes.
  final DayTypesOf dayTypes;

  /// The perek table, or null when this build has none: a boundary plan then asks
  /// its stated rate, exactly as a sefer with no map does.
  final PerekMap? Function(String nodeId)? perakim;

  /// False while the log is still folding.
  ///
  /// A fold that has not loaded is not an empty log, but for the *amount* they answer
  /// the same, and a calendar that has to wait for the fold before it can say
  /// "7 units" would blink on every start. The flag is kept rather than the
  /// distinction being lost: a reader that must not show a number before the log
  /// lands can ask.
  final bool logLoaded;

  /// The log as the package reads it, and the catalog as the package's sefer index.
  ///
  /// Supplied by [planAsksProvider] in one place rather than rebuilt per call: a mark log and a
  /// sefer index are both O(the log) and O(the catalog), and a calendar cell that rebuilt them
  /// would pay that per cell.
  ///
  /// **Required, not optional.** A test that built this object without them would silently
  /// exercise a fallback and pass while testing the wrong path — the one thing worse than a
  /// missing dependency is a quiet one.
  final model.Log log;
  final model.SeferIndex sefers;

  /// **Which step is in hand on [day]**, or null when the plan has none to offer.
  ///
  /// The reader's own answer to "where is the learner", exposed so that a writer can put
  /// a correction where the number is read from (`R3`): `+` writes a row on the step that
  /// answered, not on a plan-level table the step has already overruled.
  String? itemInHand(LearningPlan plan, Day day) {
    final position = PlanProgress.positionOn(plan, catalog, fold, day);
    final index = position.itemIndex;
    if (index < 0 || index >= plan.items.length) return null;
    return plan.items[index].id;
  }

  /// The units [plan] calls for on [day].
  ///
  /// **Answered by the model package** (adoption step 5). The plan, the log and the catalog are
  /// handed over in the package's own types and `askFor` decides: which step is in hand, which
  /// boundary speaks, what that boundary leaves, and what the step's own table says. The app's
  /// `PlanAsk` made the same decisions and `amount_parity_test` held the two to the same answer
  /// on every day of a fortnight before this switched.
  ///
  /// Three fallbacks, each with its reason:
  ///
  /// * **A plan with no steps is its own table** — it names no sefer, so there is nothing to give
  ///   the package, and `DayAmount.of` answers what the user stated (`S19` makes this old files
  ///   only, but old files still import).
  /// * **A sefer this build cannot see** answers the stated rate rather than nothing: a catalog
  ///   that has not loaded resolves no node, and a plan full of dapim would otherwise read as
  ///   finished (`R25`). "Has items" is not "readable".
  /// * **No log or no index** is the same absence, and answers the same way.
  int amountFor(LearningPlan plan, Day day) {
    final info = dayInfoFor(day);
    final kinds = dayTypes(day);
    if (plan.items.isEmpty && plan.until == null) {
      return DayAmount.of(plan, info, dayTypes: kinds);
    }
    if (plan.assignments.isEmpty || !PlanToModel.hasScope(plan, catalog)) {
      return DayAmount.of(plan, info, dayTypes: kinds);
    }
    final converted = PlanToModel.of(plan, catalog, perakim: perakim);
    final dayKinds = model.DayKinds(kinds
        .map((k) => model.DayKindAssignment(
              kindId: k,
              from: const model.Day(0),
              to: const model.Day(100000),
            ))
        .toList());
    var total = 0;
    for (final item in converted.items) {
      // A review step does not answer for the plan (`R21`): what it asks is the set the log
      // says is due, and the ledger reads that per unit.
      if (item.scope is model.ReviewScope) continue;
      final ask = model.askFor(
        plan: converted,
        item: item,
        day: PlanToModel.dayOf(day.midnight),
        kinds: dayKinds,
        log: log,
        sefers: sefers,
        plans: model.PlanIndex([converted]),
        withSpillover: false,
      );
      if (ask is model.AskCount) total += ask.units;
    }
    return total;
  }
}

/// The session's [PlanAsks].
///
/// Watches the three tables a boundary amount reads — the catalog, the folded log and
/// the perek table — so a screen built from it is rebuilt when any of them changes,
/// and so the load is started once for the whole app rather than once per cell.
final planAsksProvider = Provider<PlanAsks>((ref) {
  final catalog = ref.watch(mergedCatalogProvider).asData?.value;
  final fold = ref.watch(foldProvider).asData?.value;
  final perakim = ref.watch(perekMapsProvider).asData?.value;
  final modelLog = ref.watch(modelLogProvider);
  final modelSefers = ref.watch(modelSefersProvider);
  return PlanAsks(
    // A catalog that has not loaded answers with no nodes, which is the same
    // answer an empty one gives: the rate. A screen that shows a tree waits for it.
    catalog: catalog ?? Catalog(const []),
    // An unfolded log is the same answer as an empty one for an amount: the plan's
    // own statement. The writers that must not act on a half-read log watch
    // `foldProvider` themselves and wait for it.
    fold: fold ?? FoldLog.fold(const []),
    logLoaded: fold != null,
    dayTypes: ref.watch(dayKindsProvider).onDay,
    perakim: perakim == null ? null : (nodeId) => perakim[nodeId],
    log: modelLog,
    sefers: modelSefers,
  );
});

/// **The log and the catalog as the package reads them**, built once per emission.
///
/// Two separate providers rather than two lines inside [planAsksProvider], because both are
/// O(the log) and O(the catalog): a widget that rebuilds for an unrelated reason must not pay
/// for either, and `ref.watch` gives that for free — the value is rebuilt only when its own
/// inputs emit.
final modelLogProvider = Provider<model.Log>((ref) {
  final events = ref.watch(eventsProvider).asData?.value ?? const [];
  final catalog = ref.watch(mergedCatalogProvider).asData?.value ?? Catalog(const []);
  return LogToModel.of(events, catalog);
});

final modelSefersProvider = Provider<model.SeferIndex>((ref) {
  final catalog = ref.watch(mergedCatalogProvider).asData?.value ?? Catalog(const []);
  final perakim = ref.watch(perekMapsProvider).asData?.value;
  return SeferIndexOf.of(
    catalog,
    perakim: perakim == null ? null : (nodeId) => perakim[nodeId],
  );
});
