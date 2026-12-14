import 'dart:convert';

import 'package:chovos_model/chovos_model.dart' as model;
import 'package:chovos_hayom/application/day_kinds.dart';
import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/stats.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/features/planner/calendar_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// A kind of day, at the level a user meets it: the calendar, the day sheet, and
/// one plan that says "on a day like this, ask for this much".
///
/// **The end-to-end claim being tested is the one that matters**: marking a day,
/// from the app, changes what a plan asks for on that day — with no rule, no
/// copy of the amount, and nothing derived stored. A test that only checked the
/// table would pass while the number on the screen stayed wrong.
void main() {
  const shabbos = 'shas.moed.shabbos';
  final theDay = DateTime(2026, 1, 5);
  final dayKey = ValueKey('day-${Day.of(theDay).ordinal}');

  /// Three a day normally, one on a day marked `bein-hazmanim`.
  String planJson({Map<String, int> dayTypeAmounts = const {}}) => jsonEncode(
    PlansConfig(
      plans: [
        LearningPlan(
          id: 'daf-yomi',
          name: 'Daf Yomi',
          unitsPerDay: 3,
          when: WhenTable.ofParts(kinds: dayTypeAmounts),
          assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
          items: const [PlanItem(id: 'i1', nodeId: shabbos)],
        ),
      ],
    ).toJson(),
  );

  /// [theDay] marked `bein-hazmanim`, as the day-kind store would hold it.
  model.DayKindAssignment _assignmentForTheDay() {
    final d = Day.of(theDay);
    return model.DayKindAssignment(
      kindId: 'bein-hazmanim',
      from: model.Day(d.ordinal),
      to: model.Day(d.ordinal),
    );
  }

  Future<InMemoryPreferences> openSheet(
    WidgetTester tester, {
    String? plans,
    Map<String, String> seed = const {},
  }) async {
    final prefs = InMemoryPreferences({
      PrefKeys.scoped('default', PrefKeys.plans): plans ?? planJson(),
      ...seed,
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
          progressRepositoryProvider.overrideWithValue(memoryRepository()),
          clockProvider.overrideWithValue(() => theDay),
        ],
        child: localizedApp(home: const PlannerCalendarScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(dayKey));
    await tester.pumpAndSettle();
    return prefs;
  }

  group('the day sheet says what kind of day it is', () {
    testWidgets('an ordinary day has no kind', (tester) async {
      await openSheet(tester);
      expect(find.byKey(const ValueKey('day-types')), findsOneWidget);
      expect(find.text('No day types yet.'), findsOneWidget);
    });

    testWidgets('naming a kind marks the day it was named from', (tester) async {
      // A user who names bein hazmanim while looking at a Tuesday means that
      // Tuesday is bein hazmanim; making them create it and then hunt for it is
      // two steps where one was asked for.
      final prefs = await openSheet(tester);

      await tester.tap(find.byKey(const ValueKey('day-types')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('day-type-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'bein hazmanim');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text('bein hazmanim'), findsWidgets);
      final stored = prefs.getString(
        PrefKeys.scoped('default', PrefKeys.dayKinds),
      );
      expect(stored, isNotNull);
      expect(stored, contains('bein-hazmanim'));
    });
  });

  group('a plan that speaks about a kind of day', () {
    testWidgets('asks one on an ordinary day and another on a marked one', (
      tester,
    ) async {
      // The day marked straight into storage: the sheet's own marking is tested
      // above, and what this group is about is the amount it produces.
      final withKind = jsonEncode(
        DayKindsState(
          kinds: [
            model.Kind(
              id: 'bein-hazmanim',
              name: 'bein hazmanim',
              target: model.KindTarget.day,
            ),
          ],
          assignments: [_assignmentForTheDay()],
        ).toJson(),
      );
      await openSheet(
        tester,
        plans: planJson(dayTypeAmounts: const {'bein-hazmanim': 1}),
        seed: {PrefKeys.scoped('default', PrefKeys.dayKinds): withKind},
      );

      // Three a day, one on bein hazmanim — and the day sheet shows the one.
      expect(find.textContaining('0 of 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('ledger-daf-yomi-$shabbos-2-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ledger-daf-yomi-$shabbos-4-0')), findsNothing);
      expect(find.text('bein hazmanim'), findsWidgets);
    });
  });
}
