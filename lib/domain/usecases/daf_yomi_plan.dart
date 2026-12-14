import '../../core/day.dart';
import '../entities/catalog.dart';
import '../entities/catalog_node.dart';
import 'learning_plan.dart';
import 'recurrence.dart';

/// Where a day falls in the Daf Yomi cycle: which masechta, and which daf.
///
/// Both numbers are the cycle's own — masechta **1..40 in cycle order**, daf as
/// printed — and neither is a catalog id. The catalog ids are the app's
/// business; this is the calendar's.
class DafPosition {
  const DafPosition({required this.masechta, required this.daf});

  final int masechta;
  final int daf;

  @override
  bool operator ==(Object other) =>
      other is DafPosition && other.masechta == masechta && other.daf == daf;

  @override
  int get hashCode => Object.hash(masechta, daf);

  @override
  String toString() => 'DafPosition($masechta, $daf)';
}

/// Daf Yomi as a **plan**, laid over the catalog's Shas.
///
/// **One item, and it wraps.** The cycle is one continuous run of 2,711 dapim
/// through the whole Bavli, so the plan is one item over `shas` that starts at
/// today's daf and wraps round at the end — which is what makes it a plan the
/// model already has rather than a scheduler of its own. The catalog's leaves
/// are the cycle, in the cycle's order, with the cycle's counts: that is what
/// `test/data/daf_yomi_catalog_test.dart` pins, and this file is the reason it
/// had to be true.
///
/// **Nothing is stored but the starting point.** Which daf a day is falls out of
/// the plan's own arithmetic (`R8`: the plan declares a rate and the log answers
/// what was done), so the plan cannot drift out of step with the cycle the way a
/// stored "current daf" would.
class DafYomiPlan {
  const DafYomiPlan._();

  /// The one built-in Daf Yomi plan a profile can have. A fixed id rather than
  /// a generated one, so asking twice updates rather than duplicates — and so a
  /// later "is this the built-in one?" question has an answer that does not need
  /// to be inferred from the name.
  static const builtInId = 'daf-yomi';

  /// The catalog subtree the cycle runs through.
  static const rootId = 'shas';

  /// The catalog's masechtos, **in cycle order**.
  ///
  /// Read from the tree rather than from a list in this file: the catalog is
  /// already the ordering, and a second copy here would be a second opinion
  /// about it — the exact failure `F19` found in the data.
  static List<CatalogNode> leaves(Catalog catalog) =>
      catalog.leavesUnder(rootId).toList();

  /// The plan's unit number (1-based over the whole Bavli) for [position], or
  /// null when the position is not one the catalog can hold.
  ///
  /// Null is a real answer and it is checked rather than clamped: a daf outside
  /// its masechta's count, or a masechta outside the catalog's, would otherwise
  /// land on a neighbouring masechta's page and be believed.
  static int? unitOf(Catalog catalog, DafPosition position) {
    final all = leaves(catalog);
    if (position.masechta < 1 || position.masechta > all.length) return null;
    final leaf = all[position.masechta - 1];
    final index = position.daf - leaf.unitOffset;
    if (index < 0 || index >= leaf.unitCount) return null;
    var before = 0;
    for (var i = 0; i < position.masechta - 1; i++) {
      before += all[i].unitCount;
    }
    return before + index + 1;
  }

  /// How many dapim the whole cycle is, from the catalog.
  static int total(Catalog catalog) =>
      leaves(catalog).fold(0, (sum, leaf) => sum + leaf.unitCount);

  /// A Daf Yomi plan for someone who starts on [position]'s daf.
  ///
  /// **`ignore`, not `slide`.** Missing a day of Daf Yomi does not owe you two
  /// dapim tomorrow — the cycle moves for everybody and nobody catches up — so
  /// the honest spillover is the one that asks for today's daf and nothing else.
  /// The range wraps, so the plan never runs out.
  static LearningPlan? planFrom({
    required Catalog catalog,
    required DafPosition position,
    required Day from,
    String name = 'Daf Yomi',
  }) {
    final start = unitOf(catalog, position);
    if (start == null) return null;
    return LearningPlan(
      id: builtInId,
      name: name,
      unitsPerDay: 1,
      startDay: from,
      pacing: const AmountPerDay(1),
      items: [
        PlanItem(
          id: '$builtInId-1',
          nodeId: rootId,
          startUnit: start,
          wrapsRange: true,
        ),
      ],
      assignments: const [
        PlanAssignment(id: '$builtInId-a', rule: DailyRule()),
      ],
    );
  }
}
