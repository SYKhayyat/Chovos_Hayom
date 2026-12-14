import 'dart:convert';

import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/sorting.dart';
import 'package:chovos_hayom/application/settings.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// *Clear settings* names what it removes, and removes exactly that.
///
/// It used to name goals among them, and once goals became plans' finish dates
/// (`R22`) that sentence would have promised to delete a plan's target while doing
/// nothing of the kind — a warning under the wrong name is worse than no warning,
/// because it invites the press. So the sentence and the behaviour now agree: a
/// plan is the user's work, not a preference, and clearing preferences leaves it
/// alone. This test holds both halves.
void main() {
  testWidgets(
    'clearing settings clears custom sefarim and preferences, not plans or the log',
    (tester) async {
      final repo = memoryRepository();
      await repo.addCustomNode(
        'default',
        const CatalogNode(
          id: 'mine',
          parentId: null,
          name: 'My sefer',
          kind: NodeKind.leaf,
          unitLabel: UnitLabel.perek,
          unitCount: 5,
          unitOffset: 1,
        ),
      );
      await repo.addEvent(
        LearningEvent(
          id: 'e1',
          profileId: 'default',
          nodeId: 'shas.moed.shabbos',
          unitIndex: 2,
          action: EventAction.done,
          occurredAt: DateTime(2026, 5, 1),
          loggedAt: DateTime(2026, 5, 1),
        ),
      );
      final prefs = InMemoryPreferences({
        PrefKeys.scoped('default', PrefKeys.plans): jsonEncode(
          const PlansConfig(
            plans: [
              LearningPlan(
                id: 'mine',
                name: 'Finish Shabbos',
                unitsPerDay: 2,
                items: [PlanItem(id: 'mine-1', nodeId: 'shas.moed.shabbos')],
              ),
            ],
          ).toJson(),
        ),
        PrefKeys.themeMode: 'dark',
        PrefKeys.scoped('default', PrefKeys.sortMetric): 'percent',
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catalogRepositoryProvider.overrideWithValue(
              FakeCatalogRepository(),
            ),
            progressRepositoryProvider.overrideWithValue(repo),
            appPreferencesProvider.overrideWithValue(prefs),
          ],
          child: localizedApp(home: const SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(container.read(plansConfigProvider).plans, isNotEmpty);
      expect(container.read(settingsProvider).sort.metric, SortMetric.percent);

      await tester.scrollUntilVisible(find.text('Clear settings'), 200);
      // scrollUntilVisible stops the moment the target is attached, which can
      // leave it flush against the viewport edge where a tap misses it.
      await tester.ensureVisible(find.text('Clear settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear settings'));
      await tester.pumpAndSettle();

      // The confirmation says what goes — and what does not.
      expect(find.textContaining('are not touched'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await tester.pumpAndSettle();

      // A plan is the user's work, not a preference: a reset that deleted one
      // would be a data loss announced under the wrong name.
      expect(container.read(plansConfigProvider).plans, hasLength(1));
      expect(
        container.read(settingsProvider).sort.metric,
        isNot(SortMetric.percent),
      );
      // The theme is the *device's*, and this resets one profile. A reset that
      // changes what language or theme you are looking at is not one anybody
      // asked for — and for a Hebrew reader it would mean pressing "Clear
      // settings" and landing in English.
      expect(container.read(settingsProvider).themeMode, ThemeMode.dark);
      // Asked of the repository, not of `customNodesProvider` — nothing on this
      // screen keeps that provider alive, so it is still loading here. Which is
      // the whole reason the clear reads the repository directly: reading the
      // cache would have found an empty list and deleted nothing.
      expect(await repo.getCustomNodes('default'), isEmpty);
      // The log is history, and history is never what a settings reset touches.
      expect(await repo.getEvents('default'), hasLength(1));
    },
  );
}
