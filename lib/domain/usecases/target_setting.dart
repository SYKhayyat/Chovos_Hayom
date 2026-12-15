import '../../core/day.dart';
import '../entities/catalog.dart';
import '../entities/catalog_node.dart';
import 'learning_plan.dart';
import 'pacing_solver.dart';
import 'recurrence.dart';

/// **A target date, written the one way there is.**
///
/// This is the whole of what used to be "a goal": a sefer and a date, picked in
/// two taps. It is not a second object any more — the date is a plan's
/// `finishBy` (`R22`), so it is read by `PlanTargets`, reported by the plan
/// screen, and counted by the ledger like every other plan fact.
///
/// **Two doors, one write.** A target set from a sefer's own grid and a target
/// carried out of the calculator are the same act, and they answer the same two
/// questions in the same order:
///
/// * is there already a plan with a step over this sefer? then the target goes
///   **on that step** — an item's `finishBy`, which is exactly the field the
///   editor would have set;
/// * if not, a plan is created whose only step is this sefer, carrying the date
///   and the base rate it implies.
///
/// **The date always sits on a step, never on the plan's pacing.** One shape, so
/// the banner that reads it and the button that removes it are looking at the
/// same field; a plan built *from* a date would otherwise carry it in a second
/// place (its `pacing`), and "remove this date" would have two cases and could
/// get one of them wrong. The rate stays in the plan's pacing because that is a
/// different fact — how much a day — and it is written rather than implied: `R8`
/// says pacing is a check and never a source of amounts, so a plan that carried
/// only a date would ask for nothing on its first day, and the fast path would be
/// slower than the object it replaced.
class TargetSetting {
  const TargetSetting._();

  /// The plan that should carry a target date on [node], updated if one already
  /// covers it and created otherwise.
  ///
  /// [remaining] and [firstUnit] are read from the log by the caller — this file
  /// has no fold and no storage — and they are what make the created plan agree
  /// with work already done: a sefer with 20 dapim learned is planned for the 480
  /// that are left, not for 500 it will never ask for.
  ///
  /// Returns null when there is nothing to plan, which is the caller's cue to say
  /// so rather than write a plan that asks for a unit that is already finished.
  static LearningPlan? forNode({
    required Catalog catalog,
    required CatalogNode node,
    required Day target,
    required Day today,
    required int remaining,
    required int? firstUnit,
    required List<LearningPlan> plans,
  }) {
    if (remaining <= 0) return null;
    final covering = _coveringPlan(catalog, node, plans);
    if (covering != null) {
      final next = [
        for (final item in covering.items)
          covers(catalog, item, node) ? item.withFinishBy(target) : item,
      ];
      return covering.copyWithItems(next);
    }
    // `Day.difference`, never a `Duration`: a calendar day is 23 or 25 hours
    // twice a year and an hours-divided-by-24 truncates the 23 to zero.
    final rate = PacingSolver.perDayFlat(
      remaining: remaining,
      days: target.daysBetween(today) + 1,
    );
    // **One a day at least.** A target in the past, or one that leaves no room,
    // still has to ask for something: a plan that asks 0 would be a plan that can
    // never finish, which reads as a broken date rather than a demanding one.
    final perDay = rate < 1 ? 1 : rate;
    final id = 'target-${node.id}';
    return LearningPlan(
      id: id,
      // The sefer's own name, which is the name the user picked. Not translated:
      // a plan's name is data the learner owns and can rename.
      name: node.name,
      unitsPerDay: perDay,
      startDay: today,
      pacing: AmountPerDay(perDay),
      items: [
        PlanItem(
          id: '$id-1',
          nodeId: node.id,
          finishBy: target,
          // A leaf starts where the log has got to; a category starts at its own
          // beginning, because one `startUnit` cannot say "skip the leaves I have
          // finished and not the others" — and a plan whose remainder is a little
          // too large is a target that asks slightly more, not a target that
          // quietly asks for units already done.
          startUnit: node.isLeaf ? firstUnit : null,
        ),
      ],
      assignments: [PlanAssignment(id: '$id-a', rule: const DailyRule())],
    );
  }

  /// This plan with [target]'s date removed from every step over [node].
  ///
  /// The step is the one that was written, and removing a step's target is the
  /// inverse of setting it — no plan is deleted and no amount changes, so an
  /// undo is exactly the old plan back.
  static LearningPlan? withoutTarget({
    required Catalog catalog,
    required CatalogNode node,
    required List<LearningPlan> plans,
  }) {
    final covering = _coveringPlan(catalog, node, plans);
    if (covering == null) return null;
    final next = [
      for (final item in covering.items)
        covers(catalog, item, node) ? item.withFinishBy(null) : item,
    ];
    if (_sameItems(covering.items, next)) return null;
    return covering.copyWithItems(next);
  }

  /// Whether [item] is a step over [node] — the same sefer, or a category above it.
  ///
  /// A review step never covers anything: it carries no `nodeId` and its scope is
  /// the log, not a sefer (`R20`).
  static bool covers(Catalog catalog, PlanItem item, CatalogNode node) {
    if (item.isReview) return false;
    final id = item.nodeId;
    if (id == node.id) return true;
    // Up the tree: "Moed" covers Shabbos, and a target set on Shabbos belongs to
    // the step that already carries Moed rather than to a second plan.
    var current = node.parentId == null ? null : catalog.byId(node.parentId!);
    while (current != null) {
      if (current.id == id) return true;
      final parent = current.parentId;
      current = parent == null ? null : catalog.byId(parent);
    }
    return false;
  }

  /// The plan that already covers [node], if any — the first in the user's own
  /// order, so the answer does not move between two plans that both cover it.
  static LearningPlan? _coveringPlan(
    Catalog catalog,
    CatalogNode node,
    List<LearningPlan> plans,
  ) {
    for (final plan in plans) {
      for (final item in plan.items) {
        if (covers(catalog, item, node)) return plan;
      }
    }
    return null;
  }

  static bool _sameItems(List<PlanItem> a, List<PlanItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
