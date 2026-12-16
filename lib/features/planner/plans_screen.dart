import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/plans.dart';
import '../../app/routes.dart';
import '../../domain/usecases/learning_plan.dart';
import '../../domain/usecases/plan_to_model.dart';
import '../../domain/usecases/plan_health.dart';
import '../../domain/usecases/recurrence.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/guarded.dart';

/// The way in. Until this existed a plan was only reachable by hand-writing JSON
/// into preferences, so "a plan is an entity" was true of the model and false of
/// the app.
class PlansScreen extends ConsumerWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final config = ref.watch(plansConfigProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.plansTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.pushNamed(context, Routes.editPlan('')),
        icon: const Icon(Icons.add),
        label: Text(l10n.plansAdd),
      ),
      body: config.plans.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l10n.plansEmpty, textAlign: TextAlign.center),
              ),
            )
          : ListView.builder(
              itemCount: config.plans.length,
              itemBuilder: (context, index) {
                final plan = config.plans[index];
                return ListTile(
                  title: Text(plan.name),
                  subtitle: Text(describePlan(l10n, plan)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // **A copy is how a user makes a template** (`R23`, `S14`): the
                      // same instructions under a new name, with no history, because
                      // history is marks in the log and the copy has a new plan id
                      // (`R2`). Deliberately not behind a menu with one item in it.
                      IconButton(
                        key: ValueKey('plan-duplicate-${plan.id}'),
                        icon: const Icon(Icons.copy_all_outlined),
                        tooltip: l10n.plansDuplicate,
                        // Guarded like every other write the user starts
                        // (`write_guard_scan_test`): awaited, reported on success and
                        // recorded on failure. A copy that silently did not save is the
                        // failure mode this app must not have.
                        onPressed: () => guarded(
                          context,
                          ref,
                          () async {
                            await ref
                                .read(plansConfigProvider.notifier)
                                .duplicate(
                                  plan.id,
                                  name: l10n.plansCopyName(plan.name),
                                );
                          },
                          what: l10n.plansDuplicate,
                          success: l10n.plansCopyName(plan.name),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  // **Opens the plan's own screen, not its editor** (#47).
                  // Tapping a plan's name is a request to see that plan, and
                  // editing was never the same request — the screen has an edit
                  // button for the one who means it.
                  onTap: () =>
                      Navigator.pushNamed(context, Routes.plan(plan.id)),
                );
              },
            ),
    );
  }
}

/// One line saying what a plan actually is, so the list is readable without
/// opening every plan: how much, how often, and — because it is the decision a
/// user is most likely to have forgotten — what happens to a missed day.
String describePlan(AppLocalizations l10n, LearningPlan plan) {
  final rule = plan.assignments.isEmpty ? null : plan.assignments.first.rule;
  final amount = ruleDescription(l10n, rule);
  // **A boundary plan has no units-per-day figure to report.** `unitsPerDay` stays on
  // the plan as the fallback rate every reader without a log uses, but on a plan that
  // says "finish the perek" it is not what a day asks (`R25`) — and printing "7 units
  // a day" beside that plan's name is the same disagreement the calendar and the day
  // sheet stopped having. The list says what the plan actually asks instead.
  // **"Units per day: 0" is a rate that reads like any other and is not.** A plan whose
  // rows and base all say zero asks for nothing on any day (`S19`), and saying so is
  // the difference between a user who knows what they built and one who reads an empty
  // calendar as a broken app.
  final String perDay;
  if (PlanHealth.asksNothing(plan)) {
    perDay = l10n.plansAsksNothing;
  } else if (plan.until == PlanToModel.perekBoundary) {
    perDay = l10n.plansUntilPerek;
  } else {
    perDay = '${l10n.plansUnitsPerDay}: ${plan.unitsPerDay}';
  }
  return amount == null ? perDay : '$perDay · $amount';
}

/// A human description of *when* a plan fires, or null if it has no rule at all.
///
/// A plan with no assignment never fires, so "never" is a real state worth
/// showing rather than an empty string — a user who created a plan and sees
/// nothing on the calendar needs to be told why.
String? ruleDescription(AppLocalizations l10n, RecurrenceRule? rule) {
  if (rule == null) return null;
  if (rule is DailyRule) return l10n.plansRuleDaily;
  if (rule is WeekdayRule) {
    if (rule.weekdays.isEmpty) return l10n.plansRuleDaily;
    return '${l10n.plansRuleWeekdays} (${rule.weekdays.length})';
  }
  if (rule is DayOfMonthRule) return l10n.plansRuleDayOfMonth;
  if (rule is HebrewDayRule) return l10n.plansRuleHebrewDay;
  return l10n.plansRuleDaily;
}
