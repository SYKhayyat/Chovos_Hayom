import 'package:flutter/material.dart';

import '../../core/calendar.dart';
import '../../domain/usecases/plan_targets.dart';
import '../../l10n/generated/app_localizations.dart';
import 'naming.dart';

/// **One target, said one way.**
///
/// A target is now the only kind of date a plan races (`R22`), and it is shown in
/// three places: the plan screen, the report's list of everything being raced, and
/// a sefer's own grid. Those three used to be two different objects — a plan's
/// `finishBy` read here, and a `GoalStatus` from `GoalEvaluator` read there, with
/// `goal_status.dart` existing only to keep the two spellings from drifting.
///
/// With one object there is one rendering, and this file is it: the required rate,
/// the rate being moved, the day it lands, and the yes-or-no those numbers are for.
/// Nothing here writes anything (`R8`).

/// The first line: which date, and — for a step — which sefer.
String targetHeadline(
  AppLocalizations l10n,
  TargetCheck target,
  CalendarMode mode, {
  required bool isStep,
}) {
  final date = DateDisplay.format(target.finishBy.midnight, mode);
  return isStep
      ? l10n.planTargetsStep(target.what ?? '', date)
      : l10n.planTargetsChain(date);
}

/// The first line for a **sefer's own** banner, where the sefer is the subject.
///
/// `TargetCheck.what` is a step's label or, when it has none, its node id — and a
/// node id is not something to print above the very sefer it names. The banner
/// knows the sefer's name, so it passes it in.
String targetBannerHeadline(
  AppLocalizations l10n,
  TargetCheck target,
  CalendarMode mode, {
  required String name,
  required bool isStep,
}) {
  final date = DateDisplay.format(target.finishBy.midnight, mode);
  return isStep ? l10n.planTargetsStep(name, date) : l10n.planTargetsChain(date);
}

/// The verdict in three words, for a surface with room for one line.
///
/// Null when there is nothing to say yet: a plan that has not begun has no rate,
/// and "behind" would be a warning about a race nobody has started.
String? targetVerdict(AppLocalizations l10n, TargetCheck target) {
  if (target.isComplete) return l10n.planStandingFinished;
  if (target.isBehind) return l10n.planTargetsBehind;
  if (target.isOnPace) return l10n.planTargetsOnPace;
  return null;
}

/// The same verdict as a colour: met is green, on pace is the theme's primary,
/// behind is its error.
Color targetColor(BuildContext context, TargetCheck target) => target.isComplete
    ? Colors.green
    : (target.isBehind
          ? Theme.of(context).colorScheme.error
          : Theme.of(context).colorScheme.primary);

/// The trend arrow, from the same verdict.
IconData targetIcon(TargetCheck target) => target.isComplete
    ? Icons.emoji_events
    : (target.isBehind ? Icons.trending_down : Icons.trending_up);

/// A target in full: the headline, then the numbers and the verdict under it.
class TargetLine extends StatelessWidget {
  const TargetLine({
    super.key,
    required this.target,
    required this.mode,
    this.isStep = false,
  });

  final TargetCheck target;
  final CalendarMode mode;
  final bool isStep;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final needs = target.needsPerDay;
    final rate = target.recentPerDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          targetHeadline(l10n, target, mode, isStep: isStep),
          style: theme.textTheme.bodyLarge,
        ),
        if (target.isComplete)
          Text(l10n.planStandingFinished, style: theme.textTheme.bodySmall)
        else ...[
          if (needs != null)
            Text(
              l10n.planTargetsNeeds(
                measuredPerDayText(needs.toDouble()),
                target.remaining,
              ),
              style: theme.textTheme.bodySmall,
            ),
          if (rate == null)
            Text(l10n.planTargetsNoRate, style: theme.textTheme.bodySmall)
          else ...[
            Text(
              l10n.planTargetsDoing(measuredPerDayText(rate)),
              style: theme.textTheme.bodySmall,
            ),
            if (target.finish != null)
              Text(
                l10n.planTargetsLands(
                  DateDisplay.format(target.finish!.midnight, mode),
                ),
                style: theme.textTheme.bodySmall,
              ),
          ],
          // The yes-or-no the numbers are for, coloured through the theme so it
          // follows the app's own light/dark and error colours.
          if (target.isBehind)
            Text(
              l10n.planTargetsBehind,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            )
          else if (target.isOnPace)
            Text(l10n.planTargetsOnPace, style: theme.textTheme.bodySmall),
          // `F10`: what a slid plan promises beyond the amounts it asks for. Only
          // the chain ever has this — a step does not move the plan's own end.
          if (target.slidTo != null)
            Text(
              l10n.planTargetsSlid(
                DateDisplay.format(target.slidTo!.midnight, mode),
              ),
              style: theme.textTheme.bodySmall,
            ),
        ],
      ],
    );
  }
}
