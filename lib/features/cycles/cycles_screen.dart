import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/routes.dart';
import '../../application/cycles.dart';
import '../../application/plans.dart';
import '../../application/providers.dart';
import '../../application/settings.dart';
import '../../application/stats.dart';
import '../../core/calendar.dart';
import '../../core/daf_yomi.dart';
import '../../core/bar_actions.dart';
import '../../core/breakpoints.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../core/day.dart';
import '../../domain/usecases/daf_yomi_plan.dart';
import '../common/guarded.dart';
import '../common/naming.dart';
import '../common/unit_tick.dart';
import '../common/node_picker.dart';

/// Learning cycles: what each of your cycles calls for today, with one tap to
/// log it.
///
/// This used to be a single hardcoded Daf Yomi Bavli card. Anyone learning
/// Mishna Yomi, Rambam Yomi, Amud Yomi, a yeshiva's seder or their own chazara
/// programme had nothing — and a sefer whose transliteration didn't match the
/// catalog silently couldn't be logged, with no way to fix it. Now the built-in
/// cycles are the ones the Hebrew calendar can compute authoritatively, anything
/// else is a cycle you define, and any name mismatch is something you can link
/// by hand.
class CyclesScreen extends ConsumerWidget {
  const CyclesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final cycles = ref.watch(cyclesTodayProvider);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.cyclesTitle),
        actions: barActions(context, [
          BarAction(
            icon: Icons.tune,
            label: l10n.cyclesWhichToShow,
            onPressed: () => _showBuiltInPicker(context, ref),
          ),
          // On a keypad phone "New cycle" moves up here from the floating
          // button below, which on a 324dp screen sat squarely on top of the
          // first cycle's card. Unlike the dashboard's, this action has no
          // drawer entry to fall back on, so it has to land somewhere rather
          // than simply go.
          if (isCompact(context))
            BarAction(
              icon: Icons.add,
              label: l10n.cyclesNew,
              onPressed: () => Navigator.pushNamed(context, Routes.newCycle),
            ),
        ], moreTooltip: l10n.tooltipMore),
      ),
      floatingActionButton: isCompact(context)
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(l10n.cyclesNew),
              onPressed: () => Navigator.pushNamed(context, Routes.newCycle),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          Text(
            l10n.cyclesToday(DateDisplay.format(now, mode)),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 8),
          if (cycles.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l10n.cyclesEmpty),
              ),
            ),
          for (final cycle in cycles) _CycleCard(cycle: cycle),
        ],
      ),
    );
  }

  Future<void> _showBuiltInPicker(BuildContext context, WidgetRef ref) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final hidden = ref.watch(cyclesConfigProvider).hiddenBuiltIns;
          final notifier = ref.read(cyclesConfigProvider.notifier);
          final l10n = AppLocalizations.of(context);
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(l10n.cyclesBuiltInExplainer),
                ),
                for (final c in CalendarCycle.all)
                  SwitchListTile(
                    title: Text(calendarCycleName(l10n, c)),
                    subtitle: Text(calendarCycleDescription(l10n, c)),
                    value: !hidden.contains(c.id),
                    onChanged: (v) => guarded(
                      context,
                      ref,
                      () => notifier.setBuiltInVisible(c.id, v),
                      what: v
                          ? l10n.whatShowingCycle(calendarCycleName(l10n, c))
                          : l10n.whatHidingCycle(calendarCycleName(l10n, c)),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CycleCard extends ConsumerWidget {
  const _CycleCard({required this.cycle});
  final CycleToday cycle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    // Built-in cycles carry English names in `core/`; a user's own cycle is
    // named by the user, so it stays exactly as typed in either language.
    final name = cycleNameById(l10n, cycle.id, cycle.name);
    final description = cycleDescriptionById(l10n, cycle.id, cycle.description);
    // Watched, not read: creating the plan is what makes the button go away, and
    // a button that stayed would be an invitation to overwrite a plan the user
    // has since personalised.
    final hasDafYomiPlan = ref.watch(
      plansConfigProvider.select(
        (c) => c.plans.any((p) => p.id == DafYomiPlan.builtInId),
      ),
    );
    return Card(
      color: theme.colorScheme.primaryContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.labelLarge),
                      Text(
                        cycle.cycleNumber == null
                            ? description
                            : l10n.cycleNumber(description, cycle.cycleNumber!),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (!cycle.isBuiltIn)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 20),
                    tooltip: l10n.tooltipEditCycle,
                    onSelected: (v) => _onMenu(context, ref, v),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(l10n.actionEdit),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(l10n.actionDelete),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (cycle.units.isEmpty)
              Text(l10n.cycleNothingToday)
            else
              for (final unit in cycle.units) _UnitRow(unit: unit),
            // **A cycle can become a plan** (step 8). Daf Yomi is one item over
            // the whole Bavli that wraps, so it is a plan the model already has
            // rather than a scheduler of its own — and once it *is* the plan, the
            // day sheet, the Today list and the target reporting all work on it
            // without knowing what a cycle is.
            //
            // Only for Bavli: the Yerushalmi cycle has no catalog subtree to walk
            // (its masechtos are not in the bundled tree), so offering the
            // button would be offering a plan that cannot name its units.
            if (cycle.isBuiltIn &&
                cycle.id == CalendarCycle.bavliId &&
                !hasDafYomiPlan)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('cycle-as-plan'),
                  icon: const Icon(Icons.playlist_add_check),
                  label: Text(l10n.cyclesAsPlan),
                  onPressed: () => _asPlan(context, ref),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Make the built-in Daf Yomi cycle into the plan that carries it.
  ///
  /// The start is **today's daf**, read from the cycle's own calendar rather than
  /// counted from a remembered offset — `kosher_dart` already knows which daf this
  /// date is, including the Shekalim count change, and a second idea of "where the
  /// cycle is" would be the drift this whole step is about.
  Future<void> _asPlan(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final catalog = ref.read(mergedCatalogProvider).asData?.value;
    final now = ref.read(clockProvider)();
    final point = dafYomiBavliOn(now);
    // Nothing to say to the user in either case: the catalog always carries Shas
    // and the clock is never before 1923, so this is a "cannot happen" that is
    // cheaper to return from than to explain on a screen.
    if (catalog == null || point == null) return;
    final plan = DafYomiPlan.planFrom(
      catalog: catalog,
      position: DafPosition(masechta: point.masechta, daf: point.daf),
      from: Day.of(now),
      name: calendarCycleName(l10n, CalendarCycle.all.first),
    );
    if (plan == null) return;
    await guarded(
      context,
      ref,
      () => ref.read(plansConfigProvider.notifier).save(plan),
      what: l10n.cyclesAsPlan,
      success: l10n.cyclesAsPlanDone,
    );
  }

  Future<void> _onMenu(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    final notifier = ref.read(cyclesConfigProvider.notifier);
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    switch (action) {
      case 'edit':
        await Navigator.pushNamed(context, Routes.editCycle(cycle.id));
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.cycleDeleteTitle(cycle.name)),
            content: Text(l10n.cycleDeleteBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.actionDelete),
              ),
            ],
          ),
        );
        if (ok == true) {
          await guard.run(
            () => notifier.remove(cycle.id),
            what: l10n.whatDeletingCycle(cycle.name),
          );
        }
    }
  }
}

class _UnitRow extends ConsumerWidget {
  const _UnitRow({required this.unit});
  final ResolvedCycleUnit unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final node = unit.node;
    final day = unit.day;
    final fold = ref.watch(foldProvider).asData?.value;
    final layers = ref.watch(layerRolesProvider);
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final l10n = AppLocalizations.of(context);

    final title = node == null
        ? '${day.sefer} ${day.unit}'
        : nodeAndUnit(l10n, node, day.unit);
    // Whether the heading above already says this in Hebrew. It does when the
    // sefer resolved to a catalog node and the reader is in Hebrew — every
    // bundled node carries a `nameHebrew` — and in that case the Hebrew line
    // below was printing the same three words a second time. It is still worth
    // showing to an English reader, and to a Hebrew one whose sefer has not been
    // linked to a node yet, where the heading is a transliteration.
    final headingIsHebrew = node != null && nameIsHebrew(l10n, node);
    final isDone =
        unit.isLoggable &&
        (fold?.doneUnits(node!.id, layers).contains(day.unit) ?? false);
    final learnedOn = isDone ? fold?.doneAt(node!.id, day.unit) : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineSmall),
          if (day.seferHebrew != null && !headingIsHebrew)
            Text(
              hebrewDafLine(day.seferHebrew!, day.unit),
              style: theme.textTheme.titleMedium,
            ),
          const SizedBox(height: 12),
          if (node == null)
            _LinkPrompt(seferName: day.sefer)
          else if (!unit.isLoggable)
            Text(
              l10n.cycleUnitOutOfRange(nodeName(l10n, node), day.unit),
              style: theme.textTheme.bodySmall,
            )
          else if (isDone)
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green),
                const SizedBox(width: 8),
                // Not "logged for today" — it means this unit is done, whenever
                // that happened, and saying so was simply wrong.
                Expanded(
                  child: Text(
                    learnedOn == null
                        ? l10n.cycleAlreadyLearned
                        : l10n.cycleLearnedOn(
                            DateDisplay.format(learnedOn, mode),
                          ),
                  ),
                ),
              ],
            )
          else
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(
                l10n.cycleLogButton(unitHeading(l10n, node, day.unit)),
              ),
              // This button used to fire the write off unawaited and then say
              // "Logged ✓" whatever happened — the one place in the app where a
              // failed write was reported to the user as a success. The guard
              // awaits it, and the message is now the *consequence* of the write
              // rather than something shown alongside it.
              //
              // **The write itself is [tickUnit]** (step 3), the same statement
              // the day sheet and the Today list make. A cycle is not a plan, so
              // the mark carries **no plan id** — a claim about the learner must
              // not count towards a plan — and the day is the clock's, because a
              // cycle row has no date of its own to belong to.
              onPressed: () => tickUnit(
                context,
                ref,
                nodeId: node.id,
                unitIndex: day.unit,
                day: Day.of(ref.read(clockProvider)()),
                to: true,
                what: l10n.whatLogging(title),
                success: l10n.cycleLogged(title),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown when a cycle names a sefer the catalog has under a different spelling.
/// The old code just said "isn't in your catalog" and left it there.
class _LinkPrompt extends ConsumerWidget {
  const _LinkPrompt({required this.seferName});
  final String seferName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.cycleSeferNotInCatalog(seferName),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.link, size: 18),
          label: Text(l10n.cycleLinkToSefer),
          onPressed: () => _pick(context, ref),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final catalog = ref.read(mergedCatalogProvider).asData?.value;
    if (catalog == null) return;
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);

    // Leaves only — a cycle's sefer name resolves to something with units in
    // it — and by name, because this list is one you are *matching* a spelling
    // against rather than a tree you are navigating. Both the second line and
    // the dialog's size come from [showNodePicker]; this used to be the copy
    // whose clamp a second picker's comment pointed at while using a different
    // number.
    final chosen = await showNodePicker(
      context,
      title: l10n.cycleLinkTitle(seferName),
      choices: nodeChoices(
        l10n,
        catalog,
        where: (n) => n.isLeaf,
        order: NodeOrder.name,
        secondary: nodeOtherName,
      ),
    );
    if (chosen == null) return;
    final cycles = ref.read(cyclesConfigProvider.notifier);
    final chosenName = nodeName(l10n, chosen);
    await guard.run(
      () => cycles.mapSefer(seferName, chosen.id),
      what: l10n.whatLinkingSefer(seferName, chosenName),
      success: l10n.cycleLinked(seferName, chosenName),
    );
  }
}
