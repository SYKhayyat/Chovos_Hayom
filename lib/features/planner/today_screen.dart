import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/stats.dart';
import '../../core/day.dart';
import '../common/unit_tick.dart';

import '../../application/plans.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/naming.dart';

class PlannerTodayScreen extends ConsumerWidget {
  const PlannerTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assignments = ref.watch(todayAssignmentsProvider);
    final l10n = AppLocalizations.of(context);
    final groups = <String, List<TodayAssignment>>{};
    for (final assignment in assignments) {
      groups.putIfAbsent(assignment.plan.id, () => []).add(assignment);
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.plannerTodayTitle)),
      body: assignments.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.plannerTodayEmpty,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                for (final group in groups.values) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      group.first.plan.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  for (final assignment in group)
                    _AssignmentTile(assignment: assignment),
                ],
              ],
            ),
    );
  }
}

class _AssignmentTile extends ConsumerWidget {
  const _AssignmentTile({required this.assignment});

  final TodayAssignment assignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final node = assignment.node;
    final unit = assignment.unitIndex;
    final heading = nodeAndUnit(l10n, node, unit ?? node.unitOffset);
    final title = unit == null
        ? l10n.plannerTodayComplete
        : '${l10n.plannerTodayLogUnit(unit)} · $heading';

    return ListTile(
      leading: Icon(
        unit == null ? Icons.check_circle_outline : Icons.today_outlined,
      ),
      title: Text(title),
      subtitle: Text(assignment.assignment.label ?? l10n.plannerTodayScheduled),
      trailing: unit == null
          ? null
          : FilledButton(
              onPressed: () => _log(context, ref, unit),
              child: Text(l10n.actionMark),
            ),
    );
  }

  /// Marks the unit this row was built for — **with the plan's id**.
  ///
  /// `R2` makes provenance membership: a plan's ledger counts a unit only on a
  /// mark carrying that plan's id. This button is *on* the plan's own today list,
  /// so a mark made here that carried no id would be a tick the app asked for and
  /// then refused to count — the user would see it in the grid, in the day's
  /// progress and in the plan's total, in three different ways.
  ///
  /// The unit grid and the tree keep writing `null`, deliberately: those are
  /// claims about the learner, not about a plan.
  Future<void> _log(BuildContext context, WidgetRef ref, int unit) async {
    final l10n = AppLocalizations.of(context);
    final name = nodeAndUnit(l10n, assignment.node, unit);
    await tickUnit(
      context,
      ref,
      nodeId: assignment.unitNodeId,
      unitIndex: unit,
      day: Day.of(ref.read(clockProvider)()),
      to: true,
      planId: assignment.plan.id,
      what: l10n.whatMarkingLearned(name),
    );
  }
}
