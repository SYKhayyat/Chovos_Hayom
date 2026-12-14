import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/routes.dart';
import '../../application/backup_service.dart';
import '../../application/backup_status.dart';
import '../../application/cycles.dart';
import '../../application/profile_customisations.dart';
import '../../application/plans.dart';
import '../../application/providers.dart';
import '../../application/targets.dart';
import '../../application/settings.dart';
import '../../application/stats.dart';
import '../../core/calendar.dart';
import '../../core/day.dart';
import '../../core/parse.dart';
import '../../domain/entities/layer.dart';
import '../../domain/entities/learning_event.dart';
import '../../domain/repositories/progress_repository.dart';
import '../../domain/usecases/fold_log.dart';
import '../../domain/usecases/layer_roles.dart';
import '../../domain/usecases/target_setting.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/guarded.dart';
import '../common/naming.dart';
import '../common/text_prompt.dart';

/// What a restore would change, in the terms the user actually sees.
///
/// Reporting a restore as "removed 2 events, added 0" is true of the log and
/// useless to a reader: un-marking a unit *appends* an `undone` rather than
/// deleting the `done`, so putting that unit back means **deleting** an event,
/// never adding one — and the count reads as though nothing came back even as
/// the daf visibly returns. The log is internal; units are what the user has.
class RestoreDiff {
  const RestoreDiff({
    required this.restored,
    required this.removed,
    required this.staleEvents,
    this.customisations = 0,
  });

  /// Custom sefarim, custom mefarshim and layer settings a
  /// [ImportMode.restoreEverything] would delete. Zero for the narrower restore,
  /// which is exactly what makes the two different.
  final int customisations;

  /// **Finish dates are no longer counted here, and that is a decision.**
  /// A target is a plan's `finishBy`, and a plan travels in the settings map —
  /// which this mode replaces wholesale, exactly as it replaces the cycle list.
  /// Counting plans separately would warn about one of two lists the same mode
  /// clears, and the only honest count would be "plans", which is a different
  /// sentence about a different object. The conservation that matters is at the
  /// other end: a backup carries every plan, so a restore cannot lose one the
  /// file had.

  /// Units the backup has marked that this profile currently does not.
  final int restored;

  /// Units currently marked that the backup does not have.
  final int removed;

  /// Log entries recorded since the backup, which the restore deletes.
  final int staleEvents;

  bool get changesNothing =>
      restored == 0 &&
      removed == 0 &&
      staleEvents == 0 &&
      customisations == 0;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        children: [
          _SectionHeader(l10n.settingsSectionCalendar),
          RadioGroup<CalendarMode>(
            groupValue: settings.calendar,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setCalendar(v ?? CalendarMode.gregorian),
              what: l10n.whatChangingCalendar,
            ),
            child: Column(
              children: [
                RadioListTile(
                  value: CalendarMode.gregorian,
                  title: Text(l10n.settingsCalendarGregorian),
                ),
                RadioListTile(
                  value: CalendarMode.hebrew,
                  title: Text(l10n.settingsCalendarHebrew),
                ),
              ],
            ),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionAppearance),
          RadioGroup<ThemeMode>(
            groupValue: settings.themeMode,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setThemeMode(v ?? ThemeMode.system),
              what: l10n.whatChangingTheme,
            ),
            child: Column(
              children: [
                RadioListTile(
                  value: ThemeMode.system,
                  title: Text(l10n.settingsThemeSystem),
                ),
                RadioListTile(
                  value: ThemeMode.light,
                  title: Text(l10n.settingsThemeLight),
                ),
                RadioListTile(
                  value: ThemeMode.dark,
                  title: Text(l10n.settingsThemeDark),
                ),
              ],
            ),
          ),
          // Now a language switch, not just a direction one: this selects the
          // Hebrew string table as well as flipping the layout. The old label
          // ("Hebrew right-to-left layout") described what it could do before
          // the app's own text was translated.
          SwitchListTile(
            title: Text(l10n.settingsLanguage),
            subtitle: Text(l10n.settingsLanguageSubtitle),
            value: settings.hebrewLayout,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setHebrewLayout(v),
              what: l10n.whatChangingLanguage,
            ),
          ),
          const Divider(),
          // **The day sheet's layout, and a setting rather than a control in the
          // sheet** (#48). How many plans fall on a day is usually the same from
          // day to day, so the layout that suits a person suits their week; and a
          // switch that only appears once you have opened the sheet is a switch
          // that gets used once and then sits there.
          _SectionHeader(l10n.settingsSectionDaySheet),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(l10n.settingsDaySheetLayoutExplain),
          ),
          RadioGroup<DaySheetLayout>(
            groupValue: settings.daySheetLayout,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setDaySheetLayout(v ?? DaySheetLayout.byPlan),
              what: l10n.whatChangingDaySheetLayout,
            ),
            child: Column(
              children: [
                for (final layout in DaySheetLayout.values)
                  RadioListTile<DaySheetLayout>(
                    key: ValueKey('settings-day-sheet-${layout.name}'),
                    value: layout,
                    title: Text(_daySheetLabel(l10n, layout)),
                    subtitle: Text(_daySheetHelp(l10n, layout)),
                  ),
              ],
            ),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionReminders),
          SwitchListTile(
            title: Text(l10n.settingsDailyNudge),
            subtitle: Text(l10n.settingsDailyNudgeSubtitle),
            value: settings.reminderEnabled,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setReminderEnabled(v),
              what: l10n.whatChangingNudge,
            ),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionMeforishBars),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(l10n.settingsMeforishBarsExplainer),
          ),
          for (final layer in ref.watch(allLayersProvider))
            if (layer.id != mainLayerId) _MeforishBarSwitch(layer: layer),
          const Divider(),
          _SectionHeader(l10n.settingsSectionProfiles),
          ListTile(
            leading: const Icon(Icons.people),
            title: Text(l10n.settingsManageProfiles),
            onTap: () => Navigator.pushNamed(context, Routes.profiles),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionHistory),
          ListTile(
            leading: const Icon(Icons.history),
            title: Text(l10n.settingsBulkHistory),
            subtitle: Text(() {
              // The count, not the list: `batchHistoryProvider` rebuilds the
              // whole batch list on every mark and returns a fresh `List`,
              // which no `==` can match. This subtitle wants one number.
              final n = ref.watch(batchHistoryProvider.select((b) => b.length));
              return n == 0
                  ? l10n.settingsBulkHistoryEmpty
                  : l10n.settingsBulkHistoryCount(n);
            }()),
            onTap: () => Navigator.pushNamed(context, Routes.bulkHistory),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionBackup),
          // What the export is *for*, stated where the export is. Everything
          // else in this section is a verb; this is the fact that makes the
          // verbs matter.
          const _BackupStandingTile(),
          SwitchListTile(
            title: Text(l10n.settingsBackupReminder),
            subtitle: Text(l10n.settingsBackupReminderSubtitle),
            value: settings.backupReminderEnabled,
            onChanged: (v) => guarded(
              context,
              ref,
              () => notifier.setBackupReminderEnabled(v),
              what: l10n.whatChangingBackupReminder,
            ),
          ),
          if (settings.backupReminderEnabled)
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(l10n.settingsBackupInterval),
              subtitle: Text(
                l10n.settingsBackupIntervalSubtitle(
                  settings.backupIntervalDays,
                ),
              ),
              onTap: () => _editBackupInterval(
                context,
                ref,
                settings.backupIntervalDays,
              ),
            ),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: Text(l10n.settingsExportFile),
            subtitle: Text(l10n.settingsExportFileSubtitle),
            onTap: () => _exportToFile(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.folder_open),
            title: Text(l10n.settingsImportFile),
            subtitle: Text(l10n.settingsImportFileSubtitle),
            onTap: () => _importFromFile(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: Text(l10n.settingsRestoreFile),
            subtitle: Text(l10n.settingsRestoreFileSubtitle),
            onTap: () =>
                _importFromFile(context, ref, mode: ImportMode.restoreLog),
          ),
          // The wider one, kept separate rather than folded into the tile above.
          // "Undo my learning back to this backup" and "throw away everything
          // this profile has become since this backup" are different intentions,
          // and the second one deletes sefarim the first one keeps.
          ListTile(
            leading: Icon(
              Icons.restore_page_outlined,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(l10n.settingsRestoreEverything),
            subtitle: Text(l10n.settingsRestoreEverythingSubtitle),
            onTap: () => _importFromFile(
              context,
              ref,
              mode: ImportMode.restoreEverything,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.upload),
            title: Text(l10n.settingsExportClipboard),
            subtitle: Text(l10n.settingsExportClipboardSubtitle),
            onTap: () => _export(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.download),
            title: Text(l10n.settingsImportClipboard),
            subtitle: Text(l10n.settingsImportClipboardSubtitle),
            onTap: () => _import(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: Text(l10n.settingsCrashLog),
            subtitle: Text(l10n.settingsCrashLogSubtitle),
            onTap: () => Navigator.pushNamed(context, Routes.crashLog),
          ),
          const Divider(),
          _SectionHeader(l10n.settingsSectionReset),
          ListTile(
            leading: Icon(
              Icons.restart_alt,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(l10n.settingsClearSettings),
            subtitle: Text(l10n.settingsClearSettingsSubtitle),
            onTap: () => _clearSettings(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _clearSettings(BuildContext context, WidgetRef ref) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsClearTitle),
        content: Text(l10n.settingsClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.actionClear),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final repo = ref.read(progressRepositoryProvider);
    final profileId = ref.read(activeProfileProvider);
    final settings = ref.read(settingsProvider.notifier);

    await guard.run(
      () async {
        // Straight from the repository, not from the providers that cache it —
        // and through the same reader the export and the restore's teardown
        // use, so "everything this profile has made" is one answer rather than
        // three hand-written triples that could each be wrong differently.
        final made = await ProfileCustomisations.of(repo, profileId);

        await settings.clearAll();
        // Finish dates are no longer cleared here. They are plans' `finishBy`,
        // and plans are the user's work — the same reason "clear settings" does
        // not delete a plan. Clearing them would be a data loss announced under
        // the wrong name. (`PrefKeys.goalsFor` survives in `ownedBy` so that a
        // profile deleted on an older build still takes its old key with it.)
        // Cycles are per-profile prefs (`PrefKeys.cycles` ∈ perProfile), so
        // `settings.clearAll` already removed them from disk — but their own
        // controller cached them at build time, so invalidate it to re-read the
        // now-empty pref, or the screen keeps showing cycles that no longer exist.
        ref.invalidate(cyclesConfigProvider);
        // One transaction for the repository half: a clear that dies partway
        // used to leave some custom sefarim gone and others still there, with
        // nothing to tell the user which.
        await repo.transaction(() async {
          for (final n in made.nodes) {
            await repo.removeCustomNode(profileId, n.id);
          }
          for (final l in made.layers) {
            await repo.removeCustomLayer(profileId, l.id);
          }
          for (final c in made.configs) {
            await repo.clearLayerConfig(profileId, c.nodeId);
          }
        });
      },
      what: l10n.whatClearingSettings,
      success: l10n.settingsCleared,
    );
  }

  Future<void> _editBackupInterval(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final text = await promptForText(
      context,
      title: l10n.settingsBackupInterval,
      body: l10n.settingsBackupIntervalBody,
      label: l10n.settingsBackupIntervalLabel,
      initialValue: current.toString(),
      keyboardType: TextInputType.number,
      confirmLabel: l10n.actionSave,
      cancelLabel: l10n.actionCancel,
      // In the dialog rather than on a snackbar after it closed, which is what
      // the intervals row above does too. Same parse, same place to say no.
      validate: (v) =>
          positiveInt(v) == null ? l10n.settingsBackupIntervalInvalid : null,
    );
    if (text == null) return;
    await guard.run(
      () => ref
          .read(settingsProvider.notifier)
          .setBackupIntervalDays(positiveInt(text)!),
      what: l10n.whatSavingBackupInterval,
    );
  }

  /// Everything the backup carries.
  ///
  /// The three repository-backed lists are not passed in any more — [export]
  /// reads them itself, from the repository. They used to come off their
  /// providers here as `.asData?.value ?? const []`, and a provider still in
  /// flight (or one nothing on this screen keeps alive) reads as an **empty
  /// list**: a backup that silently leaves out your custom sefarim, your custom
  /// mefarshim and every layer setting, and says "Saved backup" about it.
  ///
  /// What is left here is the pair that really does live outside the
  /// repository, in preferences, and so has to be handed over.
  Future<String> _buildExport(WidgetRef ref) async {
    final repo = ref.read(progressRepositoryProvider);
    return BackupService(repo).export(
      ref.read(activeProfileProvider),
      settings: ref.read(settingsProvider.notifier).toBackup(),
    );
  }

  /// Import [jsonStr], applying repo data + settings + an older file's goals.
  /// Returns a sentence describing what actually happened. Validation and the
  /// repository write happen inside `importInto`; the preference-backed parts
  /// (settings, and the goal map a pre-v8 file still carries) are applied after
  /// it succeeds.
  ///
  /// Import is a **merge**: it adds events the profile doesn't already have, and
  /// never removes ones it does. Re-importing a backup into the profile it came
  /// from therefore adds nothing — the normal, correct outcome, which a bare
  /// "Imported 0 new events" makes look like a failure. So the message says
  /// which of the two it was.
  Future<String> _applyImport(
    WidgetRef ref,
    AppLocalizations l10n,
    BackupData backup, {
    ImportMode mode = ImportMode.merge,
    RestoreDiff? diff,
  }) async {
    final repo = ref.read(progressRepositoryProvider);
    final profileId = ref.read(activeProfileProvider);
    final data = await BackupService(
      repo,
    ).importInto(profileId, backup, mode: mode);
    // The two stores that live in preferences rather than in the repository, and
    // so are applied here instead of inside `importInto`. They take the mode for
    // the same reason everything inside it does: for a long time they did not,
    // and a *merge* — the mode that promises to remove nothing — overwrote every
    // setting in the profile with the file's, while *restore everything* left
    // behind every goal set since the backup. The scope of a destructive action
    // has to be the same in all of the places that implement it.
    // This whole method runs inside the guard, in both of its callers
    // (`_importFromFile` and `_import`), so these two writes are already
    // awaited, reported and — on failure — recorded under one label.
    await ref
        .read(settingsProvider.notifier)
        .applyBackup(data.settings, mode); // write-guard: ok — see above
    // An old file's target dates arrive as a map and leave as plans (`R22`).
    // Same guard, same order: the repository half has already landed, so the
    // nodes these plans name exist by the time they are written.
    await _importGoalsAsPlans(ref, data.goals); // write-guard: ok — see above
    // Cycles ride in the settings map (they are a per-profile preference) but
    // are owned by a separate controller that read the pref at build time, so it
    // must re-read now that applyBackup has rewritten it — otherwise the imported
    // cycles are on disk but not on screen until the next launch.
    ref.invalidate(cyclesConfigProvider);

    if (mode.replacesLog) {
      // Reported in units, not events. A restore that puts a daf back does it by
      // *deleting* the later `undone`, so an event-level tally reads "removed 2,
      // added 0" while the user watches a completion return.
      //
      // The customisation count comes from what the import actually deleted, not
      // from the preview, so the sentence is a report rather than a repetition.
      return restoreSummary(
        l10n,
        diff ??
            RestoreDiff(
              restored: 0,
              removed: 0,
              staleEvents: data.removedEvents,
            ),
        deletedCustomisations: data.removedCustomisations,
      );
    }
    final added = data.events.length;
    if (added > 0) return l10n.backupImported(added);
    // Nothing new. Say which kind of nothing it was, because "0" alone reads as
    // a failed import. This used to re-parse the file to find out; the parsed
    // value is right here.
    final inFile = backup.events.length;
    return inFile == 0
        ? l10n.backupNoEvents
        : l10n.backupAlreadyUpToDate(inFile);
  }

  /// Turn a file's goal map into what a target is now: **a plan step** (`R22`).
  ///
  /// A pre-v8 backup stores a target date per sefer, with no plan around it. That
  /// object no longer exists, but the user's intent does — so each entry goes
  /// through the same writer a sefer's flag uses, which puts the date on the plan
  /// that already covers the sefer or makes the plan the date implies. Doing
  /// anything else (dropping the key, or importing it as a "goal" nobody reads)
  /// would be the silent loss the backup doctrine forbids.
  ///
  /// Read off the *merged* catalog, after the repository half has landed, so a
  /// custom sefer the same file brought in can be planned for. A sefer the catalog
  /// does not know is skipped rather than given a plan over nothing: a plan whose
  /// node is missing opens as "this item no longer exists", and inventing one for
  /// a date from a stranger's file is worse than the date not arriving.
  Future<void> _importGoalsAsPlans(
    WidgetRef ref,
    Map<String, DateTime> goals,
  ) async {
    if (goals.isEmpty) return;
    // Awaited rather than read: the mapping must see the catalog *with* the
    // custom sefarim this same file has just imported, and the log with every
    // event it has just merged — otherwise a target would be planned for the
    // wrong starting unit.
    final catalog = mergeCatalog(
      await ref.read(catalogProvider.future),
      await ref.read(customNodesProvider.future),
    );
    final fold = FoldLog.fold(await ref.read(eventsProvider.future));
    final layers = ref.read(layerRolesProvider);
    final today = Day.of(ref.read(clockProvider)());
    final plans = ref.read(plansConfigProvider.notifier);
    for (final entry in goals.entries) {
      final node = catalog.byId(entry.key);
      if (node == null) continue;
      final plan = TargetSetting.forNode(
        catalog: catalog,
        node: node,
        target: Day.of(entry.value),
        today: today,
        remaining: remainingUnder(catalog, fold, node, layers),
        firstUnit: firstUndone(catalog, fold, node, layers),
        // Re-read every time: two goals for two sefarim that one plan covers
        // must land on that plan's two steps, not on two plans.
        plans: ref.read(plansConfigProvider).plans,
      );
      // One of the writes belonging to `_applyImport`, which both of its callers
      // run inside `guarded(...)`: it is awaited there, reported there and — on
      // failure — recorded there, as one import.
      if (plan != null) await plans.save(plan); // write-guard: ok — see above
    }
  }

  /// Import failures are shown verbatim when we know what is wrong — "unit count
  /// is negative" tells the user which file to stop using; "invalid data" does
  /// not.
  ///
  /// The validator's own message is still English: it names a field of the
  /// backup format, and the format is not translated. Everything around it is.
  ///
  /// Three causes, three sentences — and they must not collapse. This was a
  /// two-branch conditional whose else-arm said "the file could not be read", so
  /// a `SqliteException` from our own schema told the user their only backup was
  /// unreadable. The reasonable response to that is to delete the file and make
  /// another, which would fail the same way: a message that costs the user the
  /// thing it is describing. A failure that is ours says so, and the *Details*
  /// action on the same snackbar carries the stack.
  static String importError(AppLocalizations l10n, Object e) => switch (e) {
    BackupFormatException() => l10n.backupImportFailed(e.message),
    // The bytes were not text at all — the one failure the file really is
    // to blame for, raised by the decode in [_importFromFile].
    FormatException() => l10n.backupImportUnreadable,
    _ => l10n.backupImportAppFailure,
  };

  /// Backup and restore report through the same guard as every other write.
  /// They keep their own *success* wording only because "cancelled" is neither a
  /// success nor a failure — the file dialog closing without a choice is not
  /// something to apologise for.
  /// Whether the picker writes the chosen file itself.
  ///
  /// On Android and iOS it does — it *requires* the bytes and writes them
  /// through the storage-access framework, because the app has no path of its
  /// own to write to. On every desktop platform `saveFile` only runs the dialog
  /// and returns the chosen path, ignoring the bytes entirely, so the write is
  /// ours. Getting this wrong is silent in the worst way: the dialog succeeds,
  /// the guard reports "Saved backup", and nothing was ever written.
  static bool get _pickerWritesTheFile => Platform.isAndroid || Platform.isIOS;

  /// [path] with a `.json` suffix — the extension the import dialog filters for.
  /// A backup saved as `my-backup` cannot be selected in the dialog that
  /// restores it, and an export you cannot import is not a backup.
  static String withJsonExtension(String path) =>
      path.toLowerCase().endsWith('.json') ? path : '$path.json';

  Future<void> _exportToFile(BuildContext context, WidgetRef ref) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    var cancelled = false;
    final ok = await guard.run(() async {
      final json = await _buildExport(ref);
      final bytes = utf8.encode(json);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: l10n.backupSaveDialogTitle,
        fileName: 'chovos_hayom_backup.json',
        // Constrain the dialog to .json, so what gets written is what the
        // import dialog can see.
        type: FileType.custom,
        allowedExtensions: ['json'],
        // Required on Android/iOS; ignored on desktop — see above.
        bytes: bytes,
      );
      if (path == null) {
        cancelled = true;
        return;
      }
      if (!_pickerWritesTheFile) {
        await File(withJsonExtension(path)).writeAsBytes(bytes, flush: true);
      }
    }, what: l10n.whatExportingBackup);
    if (!ok) return;
    // Recorded only here: after the write returned, and only when the user
    // actually chose a destination. Stamping it before the dialog — or on a
    // cancel — would mark the profile safe when nothing was written, which is
    // the one failure mode this whole feature exists to prevent.
    if (!cancelled) await _recordBackup(guard, ref);
    guard.report(cancelled ? l10n.backupExportCancelled : l10n.backupSaved);
  }

  /// Stamp the profile as exported, now.
  ///
  /// Guarded like every other write, and it was not. A stamp that fails to
  /// persist is quiet in the worst direction: the user is told *Saved backup*,
  /// the tile keeps saying the profile has never been exported, and the reminder
  /// goes on nagging about learning that is in fact safe — so the one signal the
  /// user has about whether their only copy exists is wrong, with nothing said.
  /// It also ran outside any `try`, so a failure escaped as an unhandled error
  /// rather than reaching the crash log.
  Future<void> _recordBackup(WriteGuard guard, WidgetRef ref) => guard.run(
    () =>
        ref.read(lastBackupProvider.notifier).record(ref.read(clockProvider)()),
    what: AppLocalizations.of(ref.context).whatRecordingBackup,
  );

  Future<void> _importFromFile(
    BuildContext context,
    WidgetRef ref, {
    ImportMode mode = ImportMode.merge,
  }) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final replace = mode.replacesLog;
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: replace
          ? l10n.backupChooseRestoreFile
          : l10n.backupChooseFile,
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes == null) {
      guard.report(
        replace ? l10n.backupRestoreCancelled : l10n.backupImportCancelled,
      );
      return;
    }
    // Decoding is the only step where "the file could not be read" is a true
    // sentence, so it is the only step allowed to say it. Left uncaught, a
    // half-copied or binary file threw past every handler here and arrived as a
    // bare crash-log entry with no message at all.
    final String json;
    try {
      json = utf8.decode(bytes);
    } on FormatException catch (e) {
      guard.report(importError(l10n, e));
      return;
    }

    // **Decoded once**, here, where the untrusted bytes arrive. Everything
    // downstream — the preview, the count it shows, the write — takes the
    // parsed value. It used to take the string, and parsed it three or four
    // times over: on a Shas-sized log that is megabytes of `jsonDecode`
    // repeated, on the phone this app is built for.
    final BackupData backup;
    try {
      backup = BackupService.parse(json);
    } catch (e) {
      guard.report(importError(l10n, e));
      return;
    }

    // A restore undoes learning, so it says exactly what it will change before
    // it does — computed from the file the user just chose, not estimated.
    RestoreDiff? diff;
    if (replace) {
      try {
        diff = await _restoreDiff(ref, backup, mode: mode);
      } catch (e) {
        guard.report(importError(l10n, e));
        return;
      }
      if (!context.mounted) return;
      if (!await _confirmRestore(context, diff, mode)) return;
    }

    String? outcome;
    await guard.run(
      () async => outcome = await _applyImport(
        ref,
        l10n,
        backup,
        mode: mode,
        diff: diff,
      ),
      what: replace ? l10n.whatRestoringBackup : l10n.whatImportingBackup,
      describe: (e) => importError(l10n, e),
    );
    final message = outcome;
    if (message != null) guard.report(message);
  }

  /// What restoring [json] would do to this profile, in units.
  ///
  /// Restoring makes the log match the backup, so folding the backup's events
  /// *is* the state afterwards — which is why one calculation serves both the
  /// warning and the report.
  ///
  /// The subtlety that made this wrong: whether a unit counts as marked depends
  /// on the *required-layer sets*, and an import overwrites those from the
  /// backup too. Folding both sides against the current sets predicted the new
  /// log under the old rules — numbers belonging to a state that never exists.
  /// So each side is folded against the layer settings that really apply to it:
  /// today's for today, and for the outcome the settings the chosen [mode] will
  /// leave behind (the backup's alone for a full restore; the backup's overlaid
  /// on what is here for the narrower one, which upserts rather than replaces).
  Future<RestoreDiff> _restoreDiff(
    WidgetRef ref,
    BackupData backup, {
    required ImportMode mode,
  }) => restoreDiff(
    repo: ref.read(progressRepositoryProvider),
    profileId: ref.read(activeProfileProvider),
    currentRoles: ref.read(layerRolesProvider),
    catalogParents: parentsOf(ref.read(mergedCatalogProvider).asData?.value),
    backup: backup,
    mode: mode,
  );

  /// The same calculation with its inputs passed in rather than read off a
  /// `WidgetRef` — so the arithmetic that decides what a destructive action
  /// reports can be tested without a file picker, the way [restoreSummary] and
  /// [importError] already are.
  @visibleForTesting
  static Future<RestoreDiff> restoreDiff({
    required ProgressRepository repo,
    required String profileId,
    required LayerRoles currentRoles,
    required Map<String, String?> catalogParents,
    required BackupData backup,
    required ImportMode mode,
  }) async {
    final current = await repo.getEvents(profileId);

    // Inheritance walks the tree, and the backup may bring nodes of its own, so
    // the parent map is the merged catalog with the backup's rows laid over it —
    // the tree that will exist when the fold below is what the user sees.
    final parentOf = {
      ...catalogParents,
      for (final n in backup.customNodes) n.id: n.parentId,
    };
    final byNode = {
      if (!mode.replacesCustomisation)
        for (final e in await repo.getLayerConfigs(profileId)) e.nodeId: e,
      for (final e in backup.layerConfigs) e.nodeId: e,
    };
    final restoredRoles = LayerRoles.fromEntries(
      byNode.values,
      parentOf: parentOf,
    );

    // A one-shot preview of two *different* logs — what is on disk and what is
    // in the file the user just picked — run once, off any rebuild path.
    // Neither is the active profile's live log, and no index covers the second.
    Set<String> marked(
      Iterable<LearningEvent> events, // log-pass: ok — see above
      LayerRoles roles,
    ) {
      final fold = FoldLog.fold(events);
      return {
        for (final nodeId in fold.completedByNode.keys)
          for (final unit in fold.doneUnits(nodeId, roles)) '$nodeId $unit',
      };
    }

    final now = marked(current, currentRoles);
    final restored = marked(backup.events, restoredRoles);
    final backupIds = backup.events.map((e) => e.id).toSet();
    return RestoreDiff(
      restored: restored.difference(now).length,
      removed: now.difference(restored).length,
      staleEvents: current.where((e) => !backupIds.contains(e.id)).length,
      // Counted by the same method that will do the deleting, so the warning and
      // the outcome cannot disagree.
      customisations: mode.replacesCustomisation
          ? await BackupService(repo).customisationsAtRisk(profileId, backup)
          : 0,
    );
  }

  /// A sentence describing [diff] in units, for the report after a restore.
  ///
  /// [deletedCustomisations] is what the import *did* delete, which is why it is
  /// a separate argument rather than read off [diff]: the diff is a prediction,
  /// and a report that echoes the prediction cannot notice when they differ.
  static String restoreSummary(
    AppLocalizations l10n,
    RestoreDiff diff, {
    int deletedCustomisations = 0,
  }) {
    if (diff.changesNothing && deletedCustomisations == 0) {
      return l10n.restoreAlreadyMatched;
    }
    final parts = [
      if (diff.restored > 0) l10n.restoreSummaryRestored(diff.restored),
      if (diff.removed > 0) l10n.restoreSummaryRemoved(diff.removed),
      if (deletedCustomisations > 0)
        l10n.restoreSummaryDeletedCustom(deletedCustomisations),
    ];
    return parts.isEmpty
        // The log changed but nothing you can see did — e.g. only a re-log of
        // the same unit with a different date was undone. Say so plainly.
        ? l10n.restoreNoUnitChange
        : l10n.restoreSummary(parts.join('; '));
  }

  /// Confirms a restore, describing what it will change. Returns false if the
  /// file is unreadable (the error is shown) or the user backs out.
  Future<bool> _confirmRestore(
    BuildContext context,
    RestoreDiff diff,
    ImportMode mode,
  ) async {
    final l10n = AppLocalizations.of(context);
    // What this restore is about to destroy — marked units, and for the wide one
    // the customisations too. Both feed the red button: a dialog that colours
    // itself by units alone would look harmless while deleting a sefer.
    final losing = diff.removed;
    final destructive = losing > 0 || diff.customisations > 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.restoreConfirmTitle),
        content: Text(
          diff.changesNothing
              ? l10n.restoreConfirmNoChange
              : [
                  mode.replacesCustomisation
                      ? l10n.restoreConfirmIntroEverything
                      : l10n.restoreConfirmIntro,
                  if (losing > 0) l10n.restoreConfirmLosing(losing),
                  if (diff.customisations > 0)
                    l10n.restoreConfirmLosingCustom(diff.customisations),
                  if (diff.restored > 0)
                    l10n.restoreConfirmGaining(diff.restored),
                  l10n.restoreConfirmBackupFirst,
                ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: !destructive
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                    foregroundColor: Theme.of(
                      dialogContext,
                    ).colorScheme.onError,
                  ),
            child: Text(l10n.actionRestore),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final ok = await guard.run(
      () async =>
          Clipboard.setData(ClipboardData(text: await _buildExport(ref))),
      what: l10n.whatExportingClipboard,
      success: l10n.backupExportedClipboard,
    );
    // A clipboard export counts: the data left the app, which is what the
    // reminder is asking about. Where the user pastes it is their business.
    if (ok) await _recordBackup(guard, ref);
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final guard = WriteGuard.of(context, ref);
    final l10n = AppLocalizations.of(context);
    final text = await promptForText(
      context,
      title: l10n.backupImportTitle,
      hintText: l10n.backupImportHint,
      maxLines: 6,
      confirmLabel: l10n.actionImport,
      cancelLabel: l10n.actionCancel,
    );
    final payload = text ?? '';
    if (payload.isEmpty) return;

    var outcome = '';
    final ok = await guard.run(
      // Parsed inside the guard rather than before it: a pasted string is as
      // untrusted as a file, and this is the one place its format error has to
      // reach the user.
      () async =>
          outcome = await _applyImport(ref, l10n, BackupService.parse(payload)),
      what: l10n.whatImportingBackup,
      describe: (e) => importError(l10n, e),
    );
    if (!ok) return;
    guard.report(outcome);
  }
}

/// Where this profile stands: when it was last exported, and what has happened
/// since. Green once there is nothing unsaved, so the answer is readable at a
/// glance rather than needing arithmetic on a date.
class _BackupStandingTile extends ConsumerWidget {
  const _BackupStandingTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(backupStatusProvider);
    final mode = ref.watch(settingsProvider.select((s) => s.calendar));
    final scheme = Theme.of(context).colorScheme;

    // Three states, not two. The title used to key off `neverBackedUp` while the
    // icon and subtitle keyed off `unsavedUnits == 0`, and nothing reconciled
    // them — so both-true, which is every profile on its first day, read
    // "Never exported" under a green tick saying "Everything you have learned is
    // in that backup". "That backup" did not exist. `BackupReminder` is right:
    // with no events nothing is unsaved. The tile drew the wrong conclusion from
    // it, because "nothing to lose" and "nothing at risk" are the same
    // arithmetic and different sentences.
    final atRisk = status.unsavedUnits > 0;
    final safe = !atRisk && !status.neverBackedUp;

    return ListTile(
      leading: Icon(
        safe ? Icons.verified_outlined : Icons.shield_outlined,
        // Reassurance is reserved for a profile that really is covered; a fresh
        // profile is neither safe nor in danger, so it gets neither colour.
        color: safe
            ? Colors.green
            : atRisk
            ? scheme.error
            : scheme.onSurfaceVariant,
      ),
      title: Text(
        status.neverBackedUp
            ? l10n.backupNeverExported
            : l10n.backupLastExported(
                DateDisplay.format(status.lastBackupAt!, mode),
              ),
      ),
      subtitle: Text(
        atRisk
            ? l10n.backupUnsavedUnits(status.unsavedUnits)
            : status.neverBackedUp
            ? l10n.backupNothingToSaveYet
            : l10n.backupNothingUnsaved,
      ),
    );
  }
}

/// One meforish's "show its coverage bar" switch.
///
/// Its own widget so the layer's localized name is resolved once and used by
/// both the row and the message its write reports under.
class _MeforishBarSwitch extends ConsumerWidget {
  const _MeforishBarSwitch({required this.layer});
  final Layer layer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final primary = layerName(l10n, layer);
    final secondary = primary == layer.name ? layer.nameHebrew : layer.name;
    return SwitchListTile(
      title: Text(primary),
      subtitle: secondary == null || secondary == primary
          ? null
          : Text(secondary),
      value: settings.showsMeforishBar(layer.id),
      onChanged: (v) => guarded(
        context,
        ref,
        () => ref
            .read(settingsProvider.notifier)
            .setMeforishBarVisible(layer.id, v),
        what: v ? l10n.whatShowingBar(primary) : l10n.whatHidingBar(primary),
      ),
    );
  }
}

/// The three day-sheet layouts, by name — **a whole sentence each**, never a
/// word glued to a value.
///
/// [DaySheetLayout.byPlan] is first because it is the default and the only one
/// that stays readable when several plans fall on a day, and that ordering is
/// also what the radio group walks.
({String label, String help}) _daySheetLabels(
  AppLocalizations l10n,
  DaySheetLayout layout,
) => switch (layout) {
  DaySheetLayout.byPlan => (
    label: l10n.settingsDaySheetByPlan,
    help: l10n.settingsDaySheetByPlanHelp,
  ),
  DaySheetLayout.flat => (
    label: l10n.settingsDaySheetFlat,
    help: l10n.settingsDaySheetFlatHelp,
  ),
  DaySheetLayout.collapsed => (
    label: l10n.settingsDaySheetCollapsed,
    help: l10n.settingsDaySheetCollapsedHelp,
  ),
};

String _daySheetLabel(AppLocalizations l10n, DaySheetLayout layout) =>
    _daySheetLabels(l10n, layout).label;

String _daySheetHelp(AppLocalizations l10n, DaySheetLayout layout) =>
    _daySheetLabels(l10n, layout).help;

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
