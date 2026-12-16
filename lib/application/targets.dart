import 'package:chovos_model/chovos_model.dart' as model;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../domain/entities/catalog.dart';
import '../domain/entities/catalog_node.dart';
import '../domain/usecases/fold_log.dart';
import '../domain/usecases/layer_roles.dart';
import '../domain/usecases/learning_plan.dart';
import '../domain/usecases/plan_targets.dart';
import '../domain/usecases/target_setting.dart';
import 'asks.dart';
import 'day_kinds.dart';
import 'plans.dart';
import 'providers.dart';
import 'stats.dart';

/// Both targets in force for one plan: the step in hand, and the chain.
///
/// A record rather than a class: there is no behaviour here and no third value —
/// the two are computed together because a screen shows them together, and a
/// pair of providers would let one of them be stale while the other was fresh.
typedef PlanTargetPair = ({TargetCheck? step, TargetCheck? chain});

/// One plan, with whichever of its two targets exist.
typedef PlanTarget = ({LearningPlan plan, TargetCheck? step, TargetCheck? chain});

/// A target that belongs to one sefer, found through the plan that covers it.
///
/// [itemIndex] is the step the target sits on, or null when the target is the
/// plan's own — which is what decides whether a removal clears a step or says
/// there is nothing here to clear.
typedef NodeTarget = ({
  LearningPlan plan,
  int? itemIndex,
  TargetCheck check,
});

final planTargetsProvider =
    Provider.autoDispose.family<PlanTargetPair, String>((ref, id) {
      final catalog = ref.watch(mergedCatalogProvider).asData?.value;
      final fold = ref.watch(foldProvider).asData?.value;
      final plan = ref.watch(planByIdProvider(id));
      if (catalog == null || fold == null || plan == null) {
        return (step: null, chain: null);
      }
      final asOf = Day.of(ref.watch(clockProvider)());
      final layers = ref.watch(layerRolesProvider);
      final kindsState = ref.watch(dayKindsProvider);
      final kinds = kindsState.onDay;
      // The package's rate needs the kinds as **ranges**: it looks each day of the window up
      // itself, so handing it today's set would make every past day a copy of today.
      final modelKinds = model.DayKinds(kindsState.assignments);
      final log = ref.watch(modelLogProvider);
      // **The ask, so a boundary plan's verdict is about the amounts it really asks**
      // (`R25`). Without it a plan that owes "the rest of the perek" is judged against
      // its stated rate, and a learner doing exactly what the plan said is told he is
      // behind.
      final ask = ref.watch(planAsksProvider).amountFor;
      return (
        step: PlanTargets.current(
          plan,
          catalog,
          fold,
          asOf,
          layers: layers,
          dayTypes: kinds,
          ask: ask,
        ),
        chain: PlanTargets.chain(
          plan,
          catalog,
          fold,
          asOf,
          log: log,
          layers: layers,
          dayTypes: kinds,
          kinds: modelKinds,
          ask: ask,
        ),
      );
    });

/// Every plan that is racing a date — the report's list, and the reason "goals"
/// is a **query** now rather than a second store.
///
/// A goal used to be a `Map<String, DateTime>` of its own, with its own writer,
/// its own backup key and its own arithmetic (`GoalEvaluator`), answering the same
/// question [PlanTargets] answers. A target is now a plan's `finishBy` and nothing
/// else, so "what am I aiming at" is a filter over the plans the user already has
/// — and the answer cannot disagree with the plan screen, because it is the same
/// numbers read the same way.
final plansWithTargetsProvider = Provider.autoDispose<List<PlanTarget>>((ref) {
  final plans = ref.watch(plansConfigProvider).plans;
  return [
    for (final plan in plans)
      () {
        final targets = ref.watch(planTargetsProvider(plan.id));
        return (
          plan: plan,
          step: targets.step,
          chain: targets.chain,
        );
      }(),
  ].where((t) => t.step != null || t.chain != null).toList();
});

/// The target that governs one sefer, if any plan is racing a date for it.
///
/// **The step wins over the chain.** "Yoma by Chanuka" is a statement about Yoma;
/// the plan's own "these four sefarim by Purim" is about the chain, and a screen
/// on Yoma's grid should report the date somebody set for Yoma. Only when no step
/// covering this sefer carries a date does the chain answer.
final nodeTargetProvider = Provider.autoDispose.family<NodeTarget?, String>((
  ref,
  nodeId,
) {
  final catalog = ref.watch(mergedCatalogProvider).asData?.value;
  final fold = ref.watch(foldProvider).asData?.value;
  final node = catalog?.byId(nodeId);
  final plans = ref.watch(plansConfigProvider).plans;
  if (catalog == null || fold == null || node == null) return null;
  final asOf = Day.of(ref.watch(clockProvider)());
  final layers = ref.watch(layerRolesProvider);
  final kindsState = ref.watch(dayKindsProvider);
  final kinds = kindsState.onDay;
  final modelKinds = model.DayKinds(kindsState.assignments);
  final log = ref.watch(modelLogProvider);
  final ask = ref.watch(planAsksProvider).amountFor;

  for (final plan in plans) {
    for (var i = 0; i < plan.items.length; i++) {
      final item = plan.items[i];
      if (item.finishBy == null) continue;
      if (!TargetSetting.covers(catalog, item, node)) continue;
      final check = PlanTargets.forItem(
        plan,
        catalog,
        fold,
        asOf,
        i,
        layers: layers,
        dayTypes: kinds,
        ask: ask,
      );
      if (check != null) return (plan: plan, itemIndex: i, check: check);
    }
  }
  for (final plan in plans) {
    final covered = plan.items.any((i) => TargetSetting.covers(catalog, i, node));
    if (!covered) continue;
    final check = PlanTargets.chain(
      plan,
      catalog,
      fold,
      asOf,
      log: log,
      layers: layers,
      dayTypes: kinds,
      kinds: modelKinds,
      ask: ask,
    );
    if (check != null) return (plan: plan, itemIndex: null, check: check);
  }
  return null;
});

/// Set a finish date on [nodeId] — the one write behind both "finish this sefer
/// by then" doors.
///
/// Returns the plan it wrote, so the caller can report what happened without
/// re-reading the store, or null when there is nothing left to plan.
Future<LearningPlan?> setTargetForNode(
  WidgetRef ref,
  String nodeId,
  Day target,
) async {
  final catalog = ref.read(mergedCatalogProvider).asData?.value;
  final fold = ref.read(foldProvider).asData?.value;
  final node = catalog?.byId(nodeId);
  if (catalog == null || fold == null || node == null) return null;
  final layers = ref.read(layerRolesProvider);
  final today = Day.of(ref.read(clockProvider)());
  final progress = ref.read(progressNodeProvider(nodeId));
  final remaining =
      progress?.remaining ?? remainingUnder(catalog, fold, node, layers);
  final plan = TargetSetting.forNode(
    catalog: catalog,
    node: node,
    target: target,
    today: today,
    remaining: remaining,
    firstUnit: firstUndone(catalog, fold, node, layers),
    plans: ref.read(plansConfigProvider).plans,
  );
  if (plan == null) return null;
  await ref.read(plansConfigProvider.notifier).save(plan);
  return plan;
}

/// Remove the date from the step that carries it, and hand back the plan it
/// wrote so the caller can undo by writing [previous] back.
Future<LearningPlan?> clearTargetForNode(WidgetRef ref, String nodeId) async {
  final catalog = ref.read(mergedCatalogProvider).asData?.value;
  final node = catalog?.byId(nodeId);
  if (catalog == null || node == null) return null;
  final plan = TargetSetting.withoutTarget(
    catalog: catalog,
    node: node,
    plans: ref.read(plansConfigProvider).plans,
  );
  if (plan == null) return null;
  await ref.read(plansConfigProvider.notifier).save(plan);
  return plan;
}

/// The first unit of [node] the log has not finished, or null when that unit is
/// not a fact about a leaf.
///
/// Read from the log rather than stored: a plan created today for a sefer the
/// learner is halfway through must plan the half that is left (`R2a`), and the
/// half that is left is a fact about the marks.
int? firstUndone(
  Catalog catalog,
  LogFold fold,
  CatalogNode node,
  LayerRoles layers,
) {
  if (!node.isLeaf) return null;
  final done = fold.doneUnits(node.id, layers);
  for (var u = node.unitOffset; u < node.unitOffset + node.unitCount; u++) {
    if (!done.contains(u)) return u;
  }
  return null;
}

/// Units still owed under [node] — the leaf's own remainder, or the sum of every
/// leaf beneath a category.
///
/// The same addition `ProgressNode.remaining` makes, at the one place a plan
/// needs it without the whole progress tree being watched.
int remainingUnder(
  Catalog catalog,
  LogFold fold,
  CatalogNode node,
  LayerRoles layers,
) {
  if (node.isLeaf) return node.unitCount - fold.doneUnits(node.id, layers).length;
  var left = 0;
  for (final leaf in catalog.leavesUnder(node.id)) {
    left += leaf.unitCount - fold.doneUnits(leaf.id, layers).length;
  }
  return left;
}
