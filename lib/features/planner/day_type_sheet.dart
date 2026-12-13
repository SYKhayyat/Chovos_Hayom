import 'package:chovos_model/chovos_model.dart' show Kind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/day_kinds.dart';
import '../../application/settings.dart';
import '../../application/stats.dart';
import '../../core/day.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/date_field.dart';
import '../common/text_prompt.dart';

/// The kinds of day, for one date.
///
/// **A kind of day is a name the user owns**, not a setting the app ships
/// (`docs/SCHEDULE-MODEL.md` §2.3): whether a week was bein hazmanim is a fact
/// about one yeshiva's calendar, so the app cannot know it and must not guess.
/// What the app can do is keep the name and the days.
///
/// **Marking is retroactive, deliberately.** A kind is a statement about the
/// world, so marking a week that has passed corrects history — which is what a
/// user wants when they realise that last week *was* bein hazmanim after all. A
/// plan's own rules are versioned instead (`R16`); the two are different
/// statements and are stored differently.
Future<void> showDayTypesSheet(
  BuildContext context,
  WidgetRef ref,
  Day day,
  String dateLabel,
) async {
  final l10n = AppLocalizations.of(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Consumer(
        // Consumer, not the outer widget: this sheet stays open while the user
        // toggles, and every toggle must redraw the checkmarks in place rather
        // than close and reopen the sheet.
        builder: (context, innerRef, _) {
          final state = innerRef.watch(dayKindsProvider);
          final controller = innerRef.read(dayKindsProvider.notifier);
          final onThisDay = state.onDay(day);
          final kinds = [
            for (final kind in state.kinds)
              if (kind.target.name == 'day') kind,
          ];
          return ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.dayTypeTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dateLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.dayTypeHelp),
                  ],
                ),
              ),
              if (kinds.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(l10n.dayTypeNone),
                ),
              for (final kind in kinds)
                CheckboxListTile(
                  key: ValueKey('day-type-${kind.id}'),
                  value: onThisDay.contains(kind.id),
                  title: Text(kind.name),
                  onChanged: (on) => on ?? false
                      ? controller.assign(kind.id, day)
                      : controller.unassign(kind.id, day),
                ),
              // **A range, because a zman is a range.** Marking bein hazmanim
              // one day at a time is three weeks of taps for one fact; the
              // model stores a range as a range, so the sheet offers one.
              if (kinds.isNotEmpty)
                ListTile(
                  key: const ValueKey('day-type-range'),
                  leading: const Icon(Icons.date_range),
                  title: Text(l10n.dayTypeMarkRange),
                  subtitle: Text(l10n.dayTypeMarkRangeHelp),
                  onTap: () async {
                    final kind = await _pickKind(context, kinds);
                    if (kind == null || !context.mounted) return;
                    final today = Day.of(
                      innerRef.read(clockProvider)(),
                    );
                    final mode = innerRef.read(settingsProvider).calendar;
                    final from = await promptForDate(
                      context,
                      initial: day,
                      reference: today,
                      mode: mode,
                      title: l10n.dayTypeRangeFrom,
                      confirmLabel: l10n.plansSave,
                      cancelLabel: l10n.actionCancel,
                    );
                    if (from == null || !context.mounted) return;
                    final to = await promptForDate(
                      context,
                      initial: from,
                      reference: today,
                      mode: mode,
                      title: l10n.dayTypeRangeTo,
                      help: l10n.dayTypeMarkRangeHelp,
                      confirmLabel: l10n.plansSave,
                      cancelLabel: l10n.actionCancel,
                    );
                    if (to == null || !context.mounted) return;
                    // A reversed range is refused by the controller, so the
                    // sheet says which end is wrong instead of writing nothing
                    // and closing.
                    if (to < from) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.dayTypeRangeReversed)),
                      );
                      return;
                    }
                    await controller.assign(kind.id, from, to: to);
                  },
                ),
              ListTile(
                key: const ValueKey('day-type-new'),
                leading: const Icon(Icons.add),
                title: Text(l10n.dayTypeNew),
                onTap: () async {
                  final name = await promptForText(
                    context,
                    title: l10n.dayTypeNew,
                    body: l10n.dayTypeHelp,
                    label: l10n.labelName,
                    confirmLabel: l10n.actionAdd,
                    cancelLabel: l10n.actionCancel,
                  );
                  if (name == null || name.trim().isEmpty) return;
                  final kind = await controller.create(name);
                  // A kind created from a day is marked on that day. A user who
                  // names bein hazmanim while looking at Tuesday means Tuesday
                  // is bein hazmanim; making them create it and then find it is
                  // two steps where one was asked for.
                  await controller.assign(kind.id, day);
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Chooses one kind by name, or null.
Future<Kind?> _pickKind(BuildContext context, List<Kind> kinds) =>
    showModalBottomSheet<Kind>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final kind in kinds)
              ListTile(
                title: Text(kind.name),
                onTap: () => Navigator.of(sheetContext).pop(kind),
              ),
          ],
        ),
      ),
    );

/// One line for the day sheet: the kinds marked on this day, as names.
String dayTypeNames(DayKindsState state, Day day) {
  final ids = state.onDay(day);
  return [
    for (final id in ids) state.nameOf(id),
  ].join(', ');
}
