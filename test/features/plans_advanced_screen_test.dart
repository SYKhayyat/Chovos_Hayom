import 'dart:convert';

import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/stats.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/repositories/perakim_repository.dart';
import 'package:chovos_hayom/domain/repositories/progress_repository.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/features/planner/edit_plan_advanced_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// The depth of a plan: the days that differ from the base amount, and the
/// seferim it works through in order (#35).
///
/// The test that matters most here is the one about `0`. A day off is an amount
/// rather than a flag precisely so that "nothing on this day" and "not set" stay
/// different facts, and the UI is the only place that can blur them.
void main() {
  const sonim = Size(240, 324);

  late InMemoryPreferences prefs;

  setUp(() => prefs = InMemoryPreferences());

  LearningPlan seed({int unitsPerDay = 10}) => LearningPlan(
    id: 'p',
    name: 'Yoma',
    unitsPerDay: unitsPerDay,
    assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  );

  Future<void> put(LearningPlan plan) => prefs.setString(
    PrefKeys.scoped('default', PrefKeys.plans),
    jsonEncode(PlansConfig(plans: [plan]).toJson()),
  );

  PlansConfig config() {
    final raw =
        prefs.getString(PrefKeys.scoped('default', PrefKeys.plans)) ?? '{}';
    return PlansConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// The screen with [repo] as its progress store, so a test can put custom
  /// sefarim into the catalog before the screen reads it.
  ///
  /// Shared with the one that needs an extra leaf, because a fake second
  /// catalog would have made the merge — which is how a user's own sefer
  /// reaches the tree — the thing under test instead of the sequence.
  Future<void> pumpWith(
    WidgetTester tester, {
    Size? size,
    ProgressRepository? repo,
    PerakimRepository? perakim,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size ?? const Size(800, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
          progressRepositoryProvider.overrideWithValue(
            repo ?? memoryRepository(),
          ),
          clockProvider.overrideWithValue(() => DateTime(2026, 1, 10)),
          if (perakim != null)
            perakimRepositoryProvider.overrideWithValue(perakim),
        ],
        child: localizedApp(home: const EditPlanAdvancedScreen(planId: 'p')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester, {
    Size? size,
    ProgressRepository? repo,
  }) => pumpWith(tester, size: size, repo: repo);

  Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Taps the sequence's *Add a sefer* **button**.
  ///
  /// Scoped to the button because the picker's own title is the same string —
  /// `find.text('Add a sefer')` matches twice the moment the dialog is open, and
  /// a finder that matches two things taps neither.
  Future<void> tapAddSefer(WidgetTester tester) =>
      scrollAndTap(tester, find.widgetWithText(TextButton, 'Add a sefer'));

  /// Types [date] into the date dialog's field and confirms it.
  ///
  /// The field is the way a date is *named* (#32); the calendar grid beside it
  /// is the way one is found, and it is exercised in `date_field_test.dart`.
  Future<void> enterDate(WidgetTester tester, String date) async {
    await scrollAndTap(tester, find.text('Add a date'));
    await tester.enterText(find.byType(TextField).last, date);
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
  }

  /// Picks a weekday in the picker sheet, then types an amount and saves.
  Future<void> addWeekday(
    WidgetTester tester,
    String weekdayName,
    String amount,
  ) async {
    await scrollAndTap(tester, find.text('Add a weekday'));
    // A weekday that already has an override shows twice - as its row and in
    // the sheet - and the sheet is on top, so the last match is the right one.
    await scrollAndTap(tester, find.text(weekdayName).last);
    await tester.enterText(find.byType(TextField).last, amount);
    await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
  }

  group("a step's own deadline (R22)", () {
    /// The seed with one sefer in the chain, so a step exists to carry a date.
    LearningPlan seeded(String nodeId) => LearningPlan(
      id: 'p',
      name: 'Yoma',
      unitsPerDay: 10,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [PlanItem(id: 'i0', nodeId: nodeId)],
    );

    /// Taps the step's date tile and names [date] in the entry screen.
    Future<void> pickDate(
      WidgetTester tester,
      String itemId,
      String date,
    ) async {
      await scrollAndTap(tester, find.byKey(ValueKey('finish-by-$itemId')));
      await tester.enterText(find.byType(TextField).last, date);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
    }

    testWidgets('a date set on a step is saved on that step', (tester) async {
      await put(seeded('shas.moed.shabbos'));
      await pump(tester);
      expect(find.text('No date of its own'), findsOneWidget);
      await pickDate(tester, 'i0', '2026-06-01');
      await scrollAndTap(tester, find.text('Save'));

      expect(
        config().plans.single.items.single.finishBy,
        Day.of(DateTime(2026, 6, 1)),
        reason: 'the date belongs to the step, not to the plan',
      );
      expect(
        config().plans.single.pacing.finishDay,
        isNull,
        reason: "a step's target is not the plan's target",
      );
    });

    testWidgets('a date can be taken off again', (tester) async {
      await put(
        LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [
            PlanItem(
              id: 'i0',
              nodeId: 'shas.moed.shabbos',
              finishBy: Day.of(DateTime(2026, 6, 1)),
            ),
          ],
        ),
      );
      await pump(tester);
      await scrollAndTap(
        tester,
        find.byKey(const ValueKey('finish-by-clear-i0')),
      );
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.items.single.finishBy, isNull);
    });

    testWidgets('editing a range keeps the step\'s rows and its date', (
      tester,
    ) async {
      // The copy that changes one bound used to rebuild the item from scratch,
      // which quietly deleted the step's own `when` rows. This is the assertion
      // that would have caught it.
      await put(
        LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [
            PlanItem(
              id: 'i0',
              nodeId: 'shas.moed.shabbos',
              finishBy: Day.of(DateTime(2026, 6, 1)),
              when: WhenTable([
                const WhenRow(
                  kind: WhenKind.weekday,
                  amount: 3,
                  weekday: DateTime.friday,
                ),
              ]),
            ),
          ],
        ),
      );
      await pump(tester);
      await tester.enterText(find.byKey(const ValueKey('range-to-i0')), '12');
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.text('Save'));

      final item = config().plans.single.items.single;
      expect(item.endUnit, 12);
      expect(
        item.when.byWeekday,
        {DateTime.friday: 3},
        reason: 'the step keeps what it said about when it asks',
      );
      expect(item.finishBy, Day.of(DateTime(2026, 6, 1)));
    });
  });

  group('weekday overrides', () {
    testWidgets('says so when every day is the same', (tester) async {
      await put(seed());
      await pump(tester);
      expect(find.text('Every day asks the same amount.'), findsOneWidget);
    });

    testWidgets('an added weekday shows its own amount, not the base', (
      tester,
    ) async {
      await put(seed());
      await pump(tester);
      await addWeekday(tester, 'Tuesday', '5');
      // Asserted before saving: saving pops the screen, so afterwards there is
      // nothing left to read the row off.
      expect(
        find.text('5'),
        findsOneWidget,
        reason: 'the base is 10, so a row reading "10" would prove nothing',
      );
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byWeekday, {DateTime.tuesday: 5});
    });

    testWidgets('two weekdays can differ from each other', (tester) async {
      await put(seed());
      await pump(tester);
      await addWeekday(tester, 'Tuesday', '5');
      await addWeekday(tester, 'Thursday', '15');
      await scrollAndTap(tester, find.text('Save'));

      expect(config().plans.single.when.byWeekday, {
        DateTime.tuesday: 5,
        DateTime.thursday: 15,
      });
    });

    testWidgets('a weekday can be removed again', (tester) async {
      await put(
        const LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          when: WhenTable([
            WhenRow(
              kind: WhenKind.weekday,
              amount: 3,
              weekday: DateTime.friday,
            ),
          ]),
          assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
        ),
      );
      await pump(tester);
      expect(find.text('3'), findsOneWidget);

      // Keyed, because a ListView only builds what is on screen: locating the
      // row by its text, or by "the last tile", silently depends on scroll
      // position and breaks the moment a row is added or removed.
      await scrollAndTap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('weekday-${DateTime.friday}')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byWeekday, isEmpty);
    });

    testWidgets('a bad amount is refused, not saved', (tester) async {
      await put(seed());
      await pump(tester);
      await scrollAndTap(tester, find.text('Add a weekday'));
      await scrollAndTap(tester, find.text('Wednesday'));
      await tester.enterText(find.byType(TextField).last, '-3');
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(find.text('Enter a whole number, zero or more.'), findsOneWidget);

      // And the sheet is still open, so nothing was silently stored.
      expect(config().plans.single.when.byWeekday, isEmpty);
    });
  });

  group('zero is a deliberate amount, not an empty field', () {
    testWidgets('a weekday set to 0 says so', (tester) async {
      await put(seed());
      await pump(tester);
      await addWeekday(tester, 'Friday', '0');

      // "0" alone is a number the eye slides past; "0 · day off" is a fact.
      expect(find.text('0 · day off'), findsOneWidget);
      expect(
        find.text('Every day asks the same amount.'),
        findsNothing,
        reason: 'a rest day is not the same as no override',
      );

      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byWeekday, {DateTime.friday: 0});
    });

    testWidgets('a date set to 0 says so and survives the round trip', (
      tester,
    ) async {
      await put(seed());
      await pump(tester);
      // Seeded with the clock's day, which is 2026-01-10.
      await enterDate(tester, '2026-01-10');
      await tester.enterText(find.byType(TextField).last, '0');
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));

      expect(find.text('0 · day off'), findsOneWidget);
      await scrollAndTap(tester, find.text('Save'));

      final dates = config().plans.single.when.byDate;
      expect(dates, hasLength(1));
      expect(dates.values.single, 0);
    });
  });

  group('date overrides', () {
    testWidgets('says so when no date differs', (tester) async {
      await put(seed());
      await pump(tester);
      expect(find.text('Every date asks the same amount.'), findsOneWidget);
    });

    testWidgets('an added date is stored under its own day', (tester) async {
      await put(seed());
      await pump(tester);
      await enterDate(tester, '2026-01-10');
      await tester.enterText(find.byType(TextField).last, '4');
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
      await scrollAndTap(tester, find.text('Save'));

      // The clock's day, derived rather than hard-coded: a guessed ordinal is
      // how this test came to expect 11 April.
      expect(config().plans.single.when.byDate, {
        Day.of(DateTime(2026, 1, 10)): 4,
      });
    });

    // #32: a date can be *named* in either calendar, and this is the field it
    // is named in — the same parser the unit tests pin, reached through the
    // planner's own date override.
    group('a date can be typed in either calendar', () {
      testWidgets('in English, as a day and a month name', (tester) async {
        await put(seed());
        await pump(tester);
        await enterDate(tester, '4 Jan 2026');
        await tester.enterText(find.byType(TextField).last, '4');
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
        await scrollAndTap(tester, find.text('Save'));

        expect(config().plans.single.when.byDate, {
          Day.of(DateTime(2026, 1, 4)): 4,
        });
      });

      testWidgets('in transliterated Hebrew', (tester) async {
        // 4 Tevet 5786 is 24 December 2025 — the same day the parser unit test
        // pins, reached through the app this time.
        await put(seed());
        await pump(tester);
        await enterDate(tester, '4 Tevat 5786');
        await tester.enterText(find.byType(TextField).last, '4');
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
        await scrollAndTap(tester, find.text('Save'));

        expect(config().plans.single.when.byDate, {
          Day.of(DateTime(2025, 12, 24)): 4,
        });
      });

      testWidgets('in Hebrew script', (tester) async {
        await put(seed());
        await pump(tester);
        await enterDate(tester, 'ד׳ טבת תשפ״ו');
        await tester.enterText(find.byType(TextField).last, '4');
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
        await scrollAndTap(tester, find.text('Save'));

        expect(config().plans.single.when.byDate, {
          Day.of(DateTime(2025, 12, 24)): 4,
        });
      });

      testWidgets('and a day with no year takes the year on the screen', (
        tester,
      ) async {
        // The reference is the clock, not the wall clock, and the echoed date
        // below is what makes the filled-in year visible rather than implied.
        await put(seed());
        await pump(tester);
        await scrollAndTap(tester, find.text('Add a date'));
        await tester.enterText(find.byType(TextField).last, 'Jan 4');
        await tester.pumpAndSettle();
        expect(find.text('That is 2026-01-04.'), findsOneWidget);
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
        await tester.enterText(find.byType(TextField).last, '4');
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
        await scrollAndTap(tester, find.text('Save'));

        expect(config().plans.single.when.byDate, {
          Day.of(DateTime(2026, 1, 4)): 4,
        });
      });

      testWidgets('and nonsense is refused, with the dialog still open', (
        tester,
      ) async {
        await put(seed());
        await pump(tester);
        await scrollAndTap(tester, find.text('Add a date'));
        await tester.enterText(
          find.byType(TextField).last,
          'the day after tomorrow',
        );
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));

        expect(find.text('That is not a date this can read.'), findsOneWidget);
        // Still open, and nothing stored: a refusal that closes has thrown away
        // what the reader typed, which on a keypad phone is a dozen presses.
        expect(find.byType(TextField), findsWidgets);
        expect(config().plans.single.when.byDate, isEmpty);
      });

      testWidgets('and an ambiguous date is reported, not guessed', (
        tester,
      ) async {
        await put(seed());
        await pump(tester);
        await scrollAndTap(tester, find.text('Add a date'));
        await tester.enterText(find.byType(TextField).last, '4/1/2026');
        await tester.pumpAndSettle();
        await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));

        // April 1st or January 4th, both named, and neither chosen. An override
        // on the wrong day is a plan quietly asking for nothing.
        expect(
          find.textContaining('2026-01-04'),
          findsWidgets,
          reason: 'both readings are offered',
        );
        expect(find.textContaining('2026-04-01'), findsWidgets);
        expect(config().plans.single.when.byDate, isEmpty);
      });
    });

    testWidgets('a date can be removed', (tester) async {
      await put(seed(unitsPerDay: 10));
      await pump(tester);
      await enterDate(tester, '2026-01-10');
      await tester.enterText(find.byType(TextField).last, '4');
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
      await scrollAndTap(
        tester,
        find.descendant(
          of: find.byKey(ValueKey('date-${Day.of(DateTime(2026, 1, 10))}')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byDate, isEmpty);
    });
  });

  group('the item sequence', () {
    /// Picks a sefer from the shared node picker, the way a user does.
    Future<void> addSefer(WidgetTester tester, String label) async {
      await tapAddSefer(tester);
      // The row is the picker's own, and the dialog sits above the form, so the
      // last match is the one on top.
      await scrollAndTap(tester, find.text(label).last);
    }

    /// A plan whose sequence is [nodes], in order.
    LearningPlan sequenced(List<String> nodes) => LearningPlan(
      id: 'p',
      name: 'Yoma',
      unitsPerDay: 10,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [
        for (var i = 0; i < nodes.length; i++)
          PlanItem(id: 'i$i', nodeId: nodes[i]),
      ],
    );

    /// The node ids of the saved sequence, in order.
    List<String> sequence() =>
        config().plans.single.items.map((i) => i.nodeId).toList();

    /// The *Move up* / *Move down* button on the row for [id].
    ///
    /// Reached through the row's key and then the button's tooltip, because
    /// those are the two things that mean the same thing on a D-pad. The index
    /// is not a finder: a `ListView` builds lazily, so "the second tile" is a
    /// claim about scroll position that stops being true the moment a row is
    /// added.
    Finder moveButton(String id, {required bool up}) => find.descendant(
      of: find.byKey(ValueKey('item-$id')),
      matching: find.byTooltip(up ? 'Move up' : 'Move down'),
    );

    /// The [IconButton] carrying that tooltip, taken as an **ancestor** of it.
    ///
    /// `IconButton` builds the [Tooltip] inside itself rather than around it, so
    /// the tooltip finder lands one level too deep to search *downwards* for the
    /// button — which reads as "the widget is missing" and is really a finder
    /// pointing the wrong way.
    IconButton moveIconButton(
      WidgetTester tester,
      String id, {
      required bool up,
    }) => tester.widget<IconButton>(
      find
          .ancestor(
            of: moveButton(id, up: up),
            matching: find.byType(IconButton),
          )
          .first,
    );

    Finder removeButton(String id) => find.descendant(
      of: find.byKey(ValueKey('item-$id')),
      matching: find.byIcon(Icons.close),
    );

    testWidgets('a sefer can be added to the sequence', (tester) async {
      await put(seed());
      await pump(tester);
      await addSefer(tester, 'Shabbos — Shas · Moed');
      await scrollAndTap(tester, find.text('Save'));

      expect(sequence(), ['shas.moed.shabbos']);
    });

    testWidgets('a category becomes one item, not one per sefer under it', (
      tester,
    ) async {
      // "Shas · Moed" holds Shabbos and Eruvin, so a picker that expanded it
      // would add two rows and the total would count Shabbos twice.
      final repo = memoryRepository();
      await repo.addCustomNode(
        'default',
        const CatalogNode(
          id: 'shas.moed.eruvin',
          parentId: 'shas.moed',
          name: 'Eruvin',
          kind: NodeKind.leaf,
          unitLabel: UnitLabel.daf,
          unitCount: 104,
          unitOffset: 2,
        ),
      );
      await put(seed());
      await pumpWith(tester, repo: repo);
      await addSefer(tester, 'Moed — Shas');

      // Read before saving: saving pops the screen, so afterwards there is
      // nothing left to read the total off. One row, because a category is one
      // step — and the row count is the thing an expanded picker gets wrong.
      expect(find.byType(ReorderableListView), findsOneWidget);
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .where((t) => t.key.toString().contains('item-')),
        hasLength(1),
      );
      // 156 + 104, so an expanded picker would have said 416 and listed two rows.
      expect(find.text('260 units in total'), findsOneWidget);
      await scrollAndTap(tester, find.text('Save'));
      expect(sequence(), ['shas.moed']);
    });

    testWidgets('the total counts the units under every sefer in it', (
      tester,
    ) async {
      await put(sequenced(['shas.moed.shabbos', 'shas.moed']));
      await pump(tester);

      // 156 under the leaf, 156 under the category that contains it — a
      // sequence may revisit a sefer, and each item is counted once.
      expect(find.text('312 units in total'), findsOneWidget);
    });

    testWidgets('the up and down buttons reorder, and the ends cannot move off', (
      tester,
    ) async {
      await put(sequenced(['shas.moed.shabbos', 'shas.moed']));
      await pump(tester);
      // Brought into view before being read. The rows are the last thing on a
      // tall `ListView`, so they may not have been built yet — and `ensureVisible`
      // on a finder that matches nothing throws, which is the honest failure and
      // the reason this is not a silent no-op.
      await tester.ensureVisible(find.byKey(const ValueKey('item-i0')));
      await tester.pumpAndSettle();

      // The first row has nowhere up and the last nowhere down. Asserted on the
      // button rather than by tapping and finding nothing moved, because a
      // disabled button is the affordance a D-pad user is reading.
      expect(moveIconButton(tester, 'i0', up: true).onPressed, isNull);
      expect(moveIconButton(tester, 'i1', up: false).onPressed, isNull);

      // Move the second row up — the path that needs no drag gesture.
      await scrollAndTap(tester, moveButton('i1', up: true));
      await scrollAndTap(tester, find.text('Save'));

      expect(sequence(), ['shas.moed', 'shas.moed.shabbos']);
    });

    testWidgets('a sefer can be taken back out', (tester) async {
      await put(sequenced(['shas.moed.shabbos', 'shas.moed']));
      await pump(tester);
      await scrollAndTap(tester, removeButton('i0'));
      await scrollAndTap(tester, find.text('Save'));

      expect(sequence(), ['shas.moed']);
    });

    testWidgets('the flow toggle is saved alongside the sequence', (
      tester,
    ) async {
      await put(seed());
      await pump(tester);
      expect(find.text('Continue to the next sefer'), findsOneWidget);
      await scrollAndTap(tester, find.text('Continue to the next sefer'));
      await addSefer(tester, 'Shabbos — Shas · Moed');
      await scrollAndTap(tester, find.text('Save'));

      final plan = config().plans.single;
      expect(plan.flowsToNextItem, isTrue);
      expect(
        plan.items,
        hasLength(1),
        reason: 'the toggle must not cost the sequence',
      );
    });

    testWidgets('saving the sequence keeps everything not on this screen', (
      tester,
    ) async {
      // Every field below is set here and absent from this screen, which is the
      // whole risk: _applyTo() rebuilds the plan from what it can see, and a
      // field it cannot see is a field it drops. The weekday and date overrides
      // have their own group above; this is the one that has no UI here at all.
      final holiday = Day.of(DateTime(2026, 3, 2));
      final movedFrom = Day.of(DateTime(2026, 2, 1));
      final movedTo = Day.of(DateTime(2026, 2, 8));
      await put(
        LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 25,
          displayCalendar: RuleCalendar.hebrew,
          spillover: SpilloverMode.slide,
          when: WhenTable.ofParts(
            weekdays: const {DateTime.friday: 3},
            dates: {holiday: 0},
          ),
          assignments: const [
            PlanAssignment(
              id: 'a',
              rule: WeekdayRule(weekdays: {DateTime.wednesday}),
              targetNodeId: 'shas.moed.shabbos',
              unitsPerFiring: 7,
              label: 'after Shacharis',
            ),
          ],
          overrides: [
            PlanOverride(assignmentId: 'a', from: movedFrom, to: movedTo),
          ],
          items: const [PlanItem(id: 'i0', nodeId: 'shas.moed.shabbos')],
        ),
      );
      await pump(tester);
      await addSefer(tester, 'Moed — Shas');
      await scrollAndTap(tester, find.text('Save'));

      final plan = config().plans.single;
      expect(plan.name, 'Yoma');
      expect(plan.unitsPerDay, 25);
      expect(plan.displayCalendar, RuleCalendar.hebrew);
      expect(plan.spillover, SpilloverMode.slide);
      expect(plan.when.byWeekday, {DateTime.friday: 3});
      expect(plan.when.byDate, {holiday: 0});
      final a = plan.assignments.single;
      expect(a.rule, const WeekdayRule(weekdays: {DateTime.wednesday}));
      expect(a.targetNodeId, 'shas.moed.shabbos');
      expect(a.unitsPerFiring, 7);
      expect(a.label, 'after Shacharis');
      expect(plan.overrides, [
        PlanOverride(assignmentId: 'a', from: movedFrom, to: movedTo),
      ]);
    });

    testWidgets('the same sefer twice in a list keeps two distinct items', (
      tester,
    ) async {
      // The id used to be minted from the list's *length*: `'item-$length-$node'`.
      // A length is a position, not an identity, so a sefer added again once the
      // list has shrunk back to that length re-mints the id of the copy already
      // there: add Moed twice, take the first out, add Moed again, and both
      // items are `item-1-shas.moed`.
      //
      // Not hypothetical for the sequence, and it costs twice. The rows are keyed
      // by this id, so two items sharing one are two tiles Flutter collapses into
      // one — the list stops being reorderable — and `PlanPosition` reports
      // `itemId`, so the position can no longer say which sefer you are on.
      await put(seed());
      await pump(tester);
      await addSefer(tester, 'Moed — Shas');
      await addSefer(tester, 'Moed — Shas');
      // Found by the name on the row, not by a key: the id is the thing under
      // test, so the test cannot use it to find its way around.
      await scrollAndTap(
        tester,
        find.descendant(
          of: find
              .ancestor(of: find.text('Moed'), matching: find.byType(ListTile))
              .first,
          matching: find.byIcon(Icons.close),
        ),
      );
      await addSefer(tester, 'Moed — Shas');

      // Both rows are on screen and are separately addressable, which is the
      // user-visible half: two tiles sharing a key is a list that cannot be
      // reordered at all.
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .where((t) => t.key.toString().contains('item-')),
        hasLength(2),
      );
      final keys = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((t) => t.key)
          .where((k) => k.toString().contains('item-'))
          .toList();
      expect(keys.toSet(), hasLength(2), reason: 'a key is an identity');

      await scrollAndTap(tester, find.text('Save'));
      final items = config().plans.single.items;
      expect(items.map((i) => i.nodeId), ['shas.moed', 'shas.moed']);
      expect(items.map((i) => i.id).toSet(), hasLength(2));
    });
  });

  group('robustness and the D-pad device', () {
    testWidgets('a plan that no longer exists does not throw', (tester) async {
      await put(seed());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(prefs),
            catalogRepositoryProvider.overrideWithValue(
              FakeCatalogRepository(),
            ),
            progressRepositoryProvider.overrideWithValue(memoryRepository()),
            clockProvider.overrideWithValue(() => DateTime(2026, 1, 10)),
          ],
          child: localizedApp(
            home: const EditPlanAdvancedScreen(planId: 'gone'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the whole form lays out on a 240dp screen', (tester) async {
      await put(seed());
      await pump(tester, size: sonim);
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      expect(
        tester.takeException(),
        isNull,
        reason: 'the reorder row of three icon buttons is the tight spot here',
      );
    });

    testWidgets('the sequence lays out on a 240dp screen', (tester) async {
      // The test above says the reorder row is the tight spot and could not
      // check it, because with an empty sequence there is no reorder row. A
      // sequence is the point of this screen, and 240dp is the device it is
      // built for: three icon buttons plus a drag handle plus a sefer's name is
      // a row that has to fit in a screen narrower than the word.
      await put(
        const LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [
            PlanItem(id: 'i0', nodeId: 'shas.moed.shabbos'),
            PlanItem(id: 'i1', nodeId: 'shas.moed'),
          ],
        ),
      );
      await pump(tester, size: sonim);
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -120));
        await tester.pumpAndSettle();
      }
      expect(
        tester.takeException(),
        isNull,
        reason: 'a sequence row at 240dp is the whole screen width',
      );
    });
  });

  group('a review step (R20)', () {
    Future<void> addReview(WidgetTester tester, String windows) async {
      await scrollAndTap(
        tester,
        find.byKey(const ValueKey('add-review-step')),
      );
      await tester.enterText(find.byType(TextField).last, windows);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
    }

    testWidgets('typing the windows adds the step and saves it', (tester) async {
      await put(seed());
      await pump(tester);
      await addReview(tester, '7, 30');

      expect(find.text('Anything at least 7, 30 days old'), findsOneWidget);
      await scrollAndTap(tester, find.text('Save'));

      final step = config().plans.single.items.single;
      expect(step.isReview, isTrue);
      expect(step.windows, [7, 30]);
      expect(
        step.reviewOf,
        'p',
        reason: 'the plan reviews itself, which R5 makes safe',
      );
    });

    testWidgets('and a space works as well as a comma', (tester) async {
      await put(seed());
      await pump(tester);
      await addReview(tester, '7 30');
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.items.single.windows, [7, 30]);
    });

    testWidgets('but a half-typed list keeps the prompt open', (tester) async {
      // "7, x" becoming [7] would be a review the user believes happens monthly
      // and does not.
      await put(seed());
      await pump(tester);
      await scrollAndTap(
        tester,
        find.byKey(const ValueKey('add-review-step')),
      );
      await tester.enterText(find.byType(TextField).last, '7, x');
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));

      expect(find.text('Use day counts, like 7, 30.'), findsOneWidget);
      await scrollAndTap(tester, find.text('Cancel'));
      expect(config().plans.single.items, isEmpty);
    });

    testWidgets('and it can be pointed at another plan', (tester) async {
      // `R20` allows it and `R5` makes it safe: a review reads marks, never asks,
      // so two plans cannot review each other into a loop.
      await prefs.setString(
        PrefKeys.scoped('default', PrefKeys.plans),
        jsonEncode(
          PlansConfig(
            plans: [
              seed(),
              const LearningPlan(
                id: 'other',
                name: 'Navi',
                unitsPerDay: 2,
                assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
              ),
            ],
          ).toJson(),
        ),
      );
      await pump(tester);
      await scrollAndTap(
        tester,
        find.byKey(const ValueKey('add-review-step')),
      );
      await tester.enterText(find.byType(TextField).last, '7, 30');
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));

      // With more than one plan to choose from, the step asks which.
      await scrollAndTap(tester, find.byKey(const ValueKey('review-source-other')));
      await scrollAndTap(tester, find.text('Save'));

      final edited = config().plans.firstWhere((p) => p.id == 'p');
      expect(edited.items.single.reviewOf, 'other');
      expect(config().plans, hasLength(2), reason: 'the other plan is untouched');
    });

    testWidgets('tapping the step changes its windows', (tester) async {
      await put(
        LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [
            PlanItem.review(id: 'rev', ofPlanId: 'p', windows: const [7]),
          ],
        ),
      );
      await pump(tester);
      await scrollAndTap(tester, find.byKey(const ValueKey('item-rev')));
      await tester.enterText(find.byType(TextField).last, '3, 10');
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
      await scrollAndTap(tester, find.text('Save'));

      final step = config().plans.single.items.single;
      expect(step.windows, [3, 10]);
      expect(step.id, 'rev', reason: 'same step, edited — not a new one');
    });

    testWidgets('a review step has no range controls', (tester) async {
      // Its bounds are derived every day; a range field would invite a bound
      // the plan cannot honour.
      await put(
        LearningPlan(
          id: 'p',
          name: 'Yoma',
          unitsPerDay: 10,
          assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
          items: [
            PlanItem.review(id: 'rev', ofPlanId: 'p', windows: const [7]),
          ],
        ),
      );
      await pump(tester);
      expect(find.byKey(const ValueKey('add-review-step')), findsOneWidget);
      expect(
        find.text('Anything at least 7 days old'),
        findsOneWidget,
        reason: 'the step lists itself in the sequence',
      );
      expect(find.text('No end'), findsNothing);
    });
  });

  group('a run of days (R3)', () {
    LearningPlan withRange() => LearningPlan(
      id: 'p',
      name: 'Yoma',
      unitsPerDay: 10,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      when: WhenTable([
        WhenRow(
          kind: WhenKind.range,
          amount: 1,
          from: DateTime(2026, 5, 4),
          to: DateTime(2026, 5, 10),
        ),
      ]),
    );

    /// Names [date] in whichever date prompt is open, and confirms it.
    Future<void> nameDate(WidgetTester tester, String date) async {
      await tester.enterText(find.byType(TextField).last, date);
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
    }

    /// Adds a run through the three prompts: first day, last day, amount.
    Future<void> addRun(
      WidgetTester tester,
      String from,
      String to,
      String amount,
    ) async {
      await scrollAndTap(tester, find.text('Add a run of days'));
      await nameDate(tester, from);
      await nameDate(tester, to);
      await tester.enterText(find.byType(TextField).last, amount);
      await scrollAndTap(tester, find.widgetWithText(FilledButton, 'Save'));
    }

    testWidgets('a run already in the plan is on the screen, and survives a save', (
      tester,
    ) async {
      // The editor holds the plan's amounts in three small maps; a kind of row it
      // cannot draw is one it deletes on the next save. A run was that kind.
      await put(withRange());
      await pump(tester);
      expect(find.byKey(const ValueKey('range-0')), findsOneWidget);
      expect(find.text('2026-05-04 – 2026-05-10'), findsOneWidget);

      await scrollAndTap(tester, find.text('Save'));
      final row = config().plans.single.when.byRange.single;
      expect(row.amount, 1);
      expect(row.from, DateTime(2026, 5, 4));
      expect(row.to, DateTime(2026, 5, 10));
    });

    testWidgets('and a run added here reaches the plan file', (tester) async {
      await put(seed());
      await pump(tester);
      await addRun(tester, '2026-05-04', '2026-05-10', '2');
      await scrollAndTap(tester, find.text('Save'));

      final plan = config().plans.single;
      final row = plan.when.byRange.single;
      expect(row.amount, 2);
      expect(row.from, DateTime(2026, 5, 4));
      expect(row.to, DateTime(2026, 5, 10));
      expect(
        plan.when.amountFor(Day.of(DateTime(2026, 5, 6)), {}, fallback: 10),
        2,
        reason: 'the run speaks for the days it covers, and nothing else',
      );
      expect(
        plan.when.amountFor(Day.of(DateTime(2026, 5, 11)), {}, fallback: 10),
        10,
      );
    });

    testWidgets('a run that ends before it starts is refused, not swapped', (
      tester,
    ) async {
      // Swapping would invent a stretch of days the user never asked for; the
      // order he typed is the one thing the screen knows and must not "fix".
      await put(seed());
      await pump(tester);
      await scrollAndTap(tester, find.text('Add a run of days'));
      await nameDate(tester, '2026-05-20');
      await nameDate(tester, '2026-05-06');
      expect(find.text('The last day comes before the first one.'), findsOneWidget);
      expect(
        find.byType(TextField),
        findsNothing,
        reason: 'refused before the amount is asked for, not after',
      );

      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byRange, isEmpty);
    });

    testWidgets('a run lays out on a 240dp screen', (tester) async {
      // Two ISO dates and an en dash is the longest title on this screen, and the
      // screen is 240dp wide on the device the app is built for.
      await put(withRange());
      await pump(tester, size: sonim);
      // The list builds what is visible, so the tile has to be scrolled to before
      // it exists to measure — the same reason the two tests above drag.
      final tile = find.byKey(const ValueKey('range-0'));
      for (var i = 0; i < 12 && tile.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -150));
        await tester.pumpAndSettle();
      }
      expect(tile, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a run can be taken off again', (tester) async {
      await put(withRange());
      await pump(tester);
      await scrollAndTap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('range-0')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await scrollAndTap(tester, find.text('Save'));
      expect(config().plans.single.when.byRange, isEmpty);
    });
  });

  /// `R25` on the step: a boundary belongs to the sefer it is a statement about.
  ///
  /// The plan-wide switch is in the simple editor; this one has to exist because a
  /// chain can be right to finish one sefer's perakim and wrong to do it for the
  /// one after it, and the map is what says whether the boundary can even be read.
  group('a boundary on the step', () {
    LearningPlan withSefer() => const LearningPlan(
      id: 'p',
      name: 'Yoma',
      unitsPerDay: 10,
      assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [PlanItem(id: 'i1', nodeId: 'shas.moed.shabbos')],
    );

    testWidgets('is offered for a sefer whose perakim are known, and saves', (
      tester,
    ) async {
      await put(withSefer());
      await pumpWith(tester, perakim: const _Maps());
      final toggle = find.byKey(const ValueKey('until-perek-i1'));
      expect(toggle, findsOneWidget);
      expect(config().plans.single.items.single.until, isNull);

      await scrollAndTap(tester, toggle);
      await scrollAndTap(tester, find.text('Save'));

      expect(
        config().plans.single.items.single.until,
        'perek',
        reason: 'the flag is on the step, not on the plan',
      );
      expect(
        config().plans.single.until,
        isNull,
        reason: 'and the plan itself was not given a boundary by a step edit',
      );
    });

    testWidgets('is absent for a sefer whose perakim nobody has a map for', (
      tester,
    ) async {
      await put(withSefer());
      // A map for some *other* sefer: the switch is a statement about this one.
      await pumpWith(tester, perakim: const _Maps(only: 'shas.moed.other'));
      expect(find.byKey(const ValueKey('until-perek-i1')), findsNothing);
      expect(find.text('Finish the perek'), findsNothing);
    });

    testWidgets('and a saved one stays visible without a map (`F26`)', (
      tester,
    ) async {
      await prefs.setString(
        PrefKeys.scoped('default', PrefKeys.plans),
        jsonEncode(
          const PlansConfig(
            plans: [
              LearningPlan(
                id: 'p',
                name: 'Yoma',
                unitsPerDay: 10,
                assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
                items: [
                  PlanItem(
                    id: 'i1',
                    nodeId: 'shas.moed.shabbos',
                    until: 'perek',
                  ),
                ],
              ),
            ],
          ).toJson(),
        ),
      );
      await pumpWith(tester);
      final toggle = find.byKey(const ValueKey('until-perek-i1'));
      expect(toggle, findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(toggle).value,
        isTrue,
        reason: 'a row the editor cannot offer is still a row it must show',
      );
    });
  });
}

/// A perek table for one sefer, and nothing for the rest.
///
/// The real table is an asset read out of a local library (`perakim.json`); what
/// the editor asks of it is only whether **this** sefer has one, so a map for one
/// node is the whole fixture.
class _Maps implements PerakimRepository {
  const _Maps({this.only = 'shas.moed.shabbos'});

  final String only;

  @override
  Future<Map<String, PerekMap>> load() async {
    final node = fakeCatalog().byId(only);
    if (node == null) return const {};
    return {
      only: PerekMap(node: node, starts: const [2, 20, 40]),
    };
  }
}
