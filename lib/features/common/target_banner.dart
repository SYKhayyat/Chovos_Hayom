import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/plans.dart';
import '../../application/settings.dart';
import '../../application/targets.dart';
import '../../l10n/generated/app_localizations.dart';
import 'guarded.dart';
import 'target_line.dart';

/// A target date as a sefer's own grid wears it: a tinted strip across the top of
/// the sefer it belongs to, saying the date and whether you are keeping to it.
///
/// It reports the plan's own reading (`TargetCheck`) rather than any stored status,
/// so it cannot disagree with the plan screen — and its one verb, [clearTargetWithUndo],
/// removes the date from the step that carries it, which is a plan edit and says so.
class TargetBanner extends ConsumerWidget {
  const TargetBanner({
    super.key,
    required this.target,
    required this.nodeId,
    required this.name,
  });

  final NodeTarget target;
  final String nodeId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final l10n = AppLocalizations.of(context);
    final color = targetColor(context, target.check);
    final verdict = targetVerdict(l10n, target.check);
    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(targetIcon(target.check), color: color, size: 18),
          const SizedBox(width: 8),
          // No `Expanded` on a 240dp screen would push the close button off the
          // row; without it the sentence wraps under the icon instead.
          Expanded(
            child: Text(
              [
                targetBannerHeadline(
                  l10n,
                  target.check,
                  mode,
                  name: name,
                  isStep: target.itemIndex != null,
                ),
                ?verdict,
              ].join(' · '),
              style: TextStyle(color: color),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: l10n.tooltipRemoveTarget,
            onPressed: () =>
                clearTargetWithUndo(context, ref, nodeId: nodeId, name: name),
          ),
        ],
      ),
    );
  }
}

/// Removes the target from the step that carries it, offering an Undo that writes
/// **the whole previous plan** back.
///
/// Writing the plan back rather than a date is what makes the undo exact: the
/// removal may have cleared a step's date inside a chain, and restoring one field
/// by hand is how an undo silently disagrees with what was there.
Future<void> clearTargetWithUndo(
  BuildContext context,
  WidgetRef ref, {
  required String nodeId,
  required String name,
}) async {
  final previous = ref.read(nodeTargetProvider(nodeId))?.plan;
  final guard = WriteGuard.of(context, ref);
  final l10n = AppLocalizations.of(context);
  // Captured **before** the write, not read inside the undo: removing the last
  // target removes the banner, so the `ref` that started this is gone by the time
  // Undo is pressed — and a closure reaching through a disposed `ConsumerWidget`
  // fails inside the guard, where it reads as "the restore failed" rather than as
  // the plumbing mistake it is.
  final plans = ref.read(plansConfigProvider.notifier);
  if (previous == null) return;
  await guard.run(
    () => clearTargetForNode(ref, nodeId),
    what: l10n.whatRemovingTarget(name),
    success: l10n.targetRemovedFor(name),
    undo: SnackBarAction(
      label: l10n.actionUndo,
      // Restoring is itself a write, so it reports like one rather than silently
      // doing nothing if it fails.
      onPressed: () => guard.run(
        () => plans.save(previous),
        what: l10n.whatRestoringTarget(name),
      ),
    ),
  );
}
