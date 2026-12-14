import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/plans.dart';
import '../../application/settings.dart';
import '../../application/targets.dart';
import '../../app/routes.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/target_line.dart';
import 'report_screen.dart';

/// Everything you are racing a date for, and whether you are keeping to it.
///
/// **This is a query now, not a store.** It used to list a `Map<String, DateTime>`
/// of goals, with its own writer, its own backup key and its own arithmetic in
/// `GoalEvaluator` — a second answer to the question the plans already answer.
/// A target date is a plan's `finishBy` (`R22`), so this section is a filter over
/// the plans the user has, read through the same `PlanTargets` the plan screen
/// reads. That is why there is nothing here to remove: the date lives on the plan,
/// and a plan is edited where a plan is shown.
///
/// It also used to be unable to create the thing it listed — its only verb was
/// *delete*, and its empty state sent you elsewhere. That is still true of this
/// section, deliberately: a target is made in the plan it belongs to (or, in one
/// tap, from a sefer's own flag), and the empty state points at the calculator,
/// which is where the date and the picker already are.
class TargetsSection extends ConsumerWidget {
  const TargetsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targets = ref.watch(plansWithTargetsProvider);
    final l10n = AppLocalizations.of(context);

    if (targets.isEmpty) {
      return ReportEmpty(message: l10n.targetsEmpty, action: const _SetTarget());
    }
    return ReportBody(
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          for (final target in targets)
            _TargetRow(planId: target.plan.id, id: target.plan.id),
        ],
      ),
    );
  }
}

/// Sends you to the Calculator tab, which is where a target date is worked out.
class _SetTarget extends StatelessWidget {
  const _SetTarget();

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      icon: const Icon(Icons.flag_outlined, size: 18),
      label: Text(AppLocalizations.of(context).targetsSetOne),
      // To the Calculator, which is where a date and the rate it implies are
      // worked out — the one place in the app that answers "what do I need a day".
      onPressed: () => DefaultTabController.of(
        context,
      ).animateTo(ReportSection.calculator.index),
    );
  }
}

class _TargetRow extends ConsumerWidget {
  const _TargetRow({required this.planId, required this.id});
  final String planId;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final targets = ref.watch(planTargetsProvider(planId));
    final plan = ref.watch(planByIdProvider(planId));
    final l10n = AppLocalizations.of(context);
    final step = targets.step;
    final chain = targets.chain;
    if (plan == null || (step == null && chain == null)) {
      return const SizedBox.shrink();
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: InkWell(
        // The plan is where the date can be changed or taken off, so the row's
        // one verb is "show me the plan" rather than a delete that would rewrite
        // a schedule from a report.
        onTap: () => Navigator.pushNamed(context, Routes.plan(planId)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    targetIcon(chain ?? step!),
                    color: targetColor(context, chain ?? step!),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      plan.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    semanticLabel: l10n.targetsOpenPlan,
                  ),
                ],
              ),
              if (step != null) ...[
                const SizedBox(height: 8),
                TargetLine(key: ValueKey('target-step-$id'), target: step, mode: mode, isStep: true),
              ],
              if (chain != null) ...[
                const SizedBox(height: 8),
                TargetLine(key: ValueKey('target-chain-$id'), target: chain, mode: mode),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
