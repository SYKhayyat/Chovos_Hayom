import 'dart:convert';

import 'package:chovos_hayom/app/routes.dart';
import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/stats.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/layer.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/repositories/progress_repository.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/features/reports/calculator_section.dart';
import 'package:chovos_hayom/features/reports/chazara_section.dart';
import 'package:chovos_hayom/features/reports/targets_section.dart';
import 'package:chovos_hayom/features/reports/mefarshim_section.dart';
import 'package:chovos_hayom/features/reports/overview_section.dart';
import 'package:chovos_hayom/features/reports/report_screen.dart';
import 'package:chovos_hayom/features/reports/siyumim_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// The report — five tabs that used to be five routes.
///
/// Each section is checked for the two things it can get wrong below whatever
/// its domain function says: that the empty state renders (it is what a new user
/// sees, and three of the five are empty for months) and that a populated one
/// puts the domain's numbers on the screen. On top of that the *shell* is
/// checked for the guarantee the merge had to keep — every old route name still
/// opens the report, on its own tab — and for the thing the merge made possible:
/// the Calculator's "By date" answer can now be kept as a finish date, so the
/// Targets section is no longer a screen whose only verb is delete.
void main() {
  const profile = 'default';

  LearningEvent done(
    int unit, {
    required String id,
    DateTime? at,
    List<String> layers = const [mainLayerId],
    String node = 'shas.moed.shabbos',
  }) => LearningEvent(
    id: id,
    profileId: profile,
    nodeId: node,
    unitIndex: unit,
    action: EventAction.done,
    occurredAt: at ?? DateTime(2026, 1, 1),
    loggedAt: at ?? DateTime(2026, 1, 1),
    layers: layers,
  );

  Widget app(
    Widget home,
    ProgressRepository repo, {
    AppPreferences? prefs,
    DateTime? now,
  }) => ProviderScope(
    overrides: [
      catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
      progressRepositoryProvider.overrideWithValue(repo),
      appPreferencesProvider.overrideWithValue(prefs ?? InMemoryPreferences()),
      clockProvider.overrideWithValue(() => now ?? DateTime(2026, 1, 10)),
    ],
    child: localizedApp(home: home),
  );

  /// One section on its own, under the Scaffold and tab controller the shell
  /// would have supplied.
  Widget section(
    Widget body,
    ProgressRepository repo, {
    AppPreferences? prefs,
    DateTime? now,
  }) => app(reportSection(body), repo, prefs: prefs, now: now);

  int selectedTab(WidgetTester tester) =>
      DefaultTabController.of(tester.element(find.byType(TabBarView))).index;

  group('the shell', () {
    testWidgets('every old route name opens the report on its own tab', (
      tester,
    ) async {
      // The merge is a design change; the names are a contract with anything
      // outside the app that holds one — a deep link, a shortcut, a route the
      // OS restores. Retiring them would have been a broken link for nothing.
      const expected = {
        Routes.stats: ReportSection.overview,
        Routes.calculator: ReportSection.calculator,
        Routes.targets: ReportSection.targets,
        Routes.siyumim: ReportSection.siyumim,
        Routes.mefarshim: ReportSection.mefarshim,
        // #46: the chazara report is a tab, and the route name it used to have
        // as a screen of its own now opens it there — so an old link to
        // `/chazara` still lands somewhere real.
        Routes.chazara: ReportSection.chazara,
      };
      for (final entry in expected.entries) {
        final screen = AppRouter.screenFor(entry.key);
        expect(screen, isA<ReportScreen>(), reason: entry.key);
        expect(
          (screen! as ReportScreen).section,
          entry.value,
          reason: entry.key,
        );
      }
    });

    testWidgets('opens on the section its route named, not always the first', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const ReportScreen(section: ReportSection.siyumim),
          memoryRepository(),
        ),
      );
      await tester.pumpAndSettle();

      expect(selectedTab(tester), ReportSection.siyumim.index);
      expect(find.byType(SiyumimSection), findsOneWidget);
      expect(find.byType(OverviewSection), findsNothing);
    });

    testWidgets('and the tabs move between them', (tester) async {
      await tester.pumpWidget(app(const ReportScreen(), memoryRepository()));
      await tester.pumpAndSettle();

      expect(find.byType(OverviewSection), findsOneWidget);

      await tester.tap(find.text('Mefarshim'));
      await tester.pumpAndSettle();

      expect(find.byType(MefarshimSection), findsOneWidget);
      expect(selectedTab(tester), ReportSection.mefarshim.index);
    });
  });

  group('Overview', () {
    testWidgets('shows a 2-day streak and the progress chart', (tester) async {
      final repo = memoryRepository();
      await repo.addEvent(done(2, id: 'a', at: DateTime(2026, 1, 10)));
      await repo.addEvent(done(3, id: 'b', at: DateTime(2026, 1, 9)));

      await tester.pumpWidget(
        section(const OverviewSection(), repo, now: DateTime(2026, 1, 10, 12)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Streak'), findsOneWidget);
      expect(find.text('2 days'), findsOneWidget);

      // The chart sits below the (lazily-built) summary grid; scroll to it.
      await tester.scrollUntilVisible(
        find.text('Progress over time'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Progress over time'), findsOneWidget);
    });
  });

  group('Calculator', () {
    testWidgets('projects a finish date at 1/day, and again on a cycle', (
      tester,
    ) async {
      await tester.pumpWidget(
        section(
          const CalculatorSection(),
          memoryRepository(),
          now: DateTime(2026, 1, 1, 12),
        ),
      );
      await tester.pumpAndSettle();

      // Default node = root (156 units in the fake catalog), default rate = 1/day.
      expect(find.textContaining('156 of 156 left'), findsOneWidget);
      expect(find.textContaining('You will finish on'), findsOneWidget);

      await tester.tap(find.text('Cycle'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cycle length: 7 days'), findsOneWidget);
      expect(find.textContaining('You will finish on'), findsOneWidget);
    });

    testWidgets('a rest day on Shabbos pushes the date it projects', (
      tester,
    ) async {
      // The two rate boxes are a plan's base amount and a row about Saturday, so
      // the answer comes from walking days — not from dividing. That is what makes
      // this assertion possible at all: a rest day costs a day of work, and a
      // divisor would never notice.
      await tester.pumpWidget(
        section(
          const CalculatorSection(),
          memoryRepository(),
          now: DateTime(2026, 1, 1, 12),
        ),
      );
      await tester.pumpAndSettle();

      /// The "about N days" figure in the answer card.
      int projectedDays() {
        final text = tester
            .widgetList<Text>(find.textContaining('You will finish on'))
            .first
            .data!;
        return int.parse(
          RegExp(r'about (\d+) days').firstMatch(text)!.group(1)!,
        );
      }

      final flat = projectedDays();
      // The second box is the Shabbos amount; 0 is a real answer — rest.
      await tester.enterText(find.byType(TextField).at(1), '0');
      await tester.pumpAndSettle();

      final resting = projectedDays();
      expect(
        resting,
        greaterThan(flat),
        reason: 'the Saturdays it now rests on have to be made up somewhere',
      );
    });

    testWidgets(
      '"By date" keeps its answer as a finish date, and says it already has',
      (tester) async {
        // The finding this whole merge came from called the By-date mode "a goal
        // you can't save". It can now — and what it saves is a *plan step*, not a
        // separate map, so the answer is kept where a target lives (`R22`).
        final prefs = InMemoryPreferences();
        await tester.pumpWidget(
          section(
            const CalculatorSection(),
            memoryRepository(),
            prefs: prefs,
            now: DateTime(2026, 1, 1, 12),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('By date'));
        await tester.pumpAndSettle();
        expect(find.textContaining('per day to finish by'), findsOneWidget);

        await tester.tap(find.text('Keep as a finish date'));
        await tester.pumpAndSettle();

        final saved =
            jsonDecode(
                  prefs.getString(PrefKeys.scoped(profile, PrefKeys.plans))!,
                )
                as Map;
        final plans = PlansConfig.fromJson(
          saved.cast<String, dynamic>(),
        ).plans;
        expect(
          plans,
          hasLength(1),
          reason: 'one plan, for the one sefer the calculator was pointed at',
        );
        final step = plans.single.items.single;
        expect(step.finishBy, Day.of(DateTime(2027, 1, 1)));
        // `startUnit` is the log's answer for a leaf and null for a category,
        // where one number cannot say "skip the leaves I have finished and not
        // the others" — so what is asserted is that the step names the node the
        // calculator was pointed at, whichever kind it is.
        expect(step.nodeId, isNotEmpty);

        // Disabled rather than gone: a control that vanishes once it has worked
        // reads as broken.
        expect(find.text('Keep as a finish date'), findsNothing);
        final button = tester.widget<FilledButton>(
          find.byType(FilledButton).first,
        );
        expect(button.onPressed, isNull);
        expect(find.text('Finish date kept'), findsOneWidget);
      },
    );

    testWidgets(
      'and the rate it showed is the rate that target then reports',
      (tester) async {
        // Two places, one arithmetic. The calculator answers in whole units now
        // (`PacingSolver.perDayFlat`), because a plan asks for whole units — so
        // this asserts the same string appears in both, which is the only
        // assertion that survives the two being different functions in different
        // files.
        final prefs = InMemoryPreferences();
        await tester.pumpWidget(
          app(
            const ReportScreen(section: ReportSection.calculator),
            memoryRepository(),
            prefs: prefs,
            now: DateTime(2026, 1, 1, 12),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('By date'));
        await tester.pumpAndSettle();

        final answer = tester
            .widgetList<Text>(find.textContaining('per day to finish by'))
            .first
            .data!;
        final rate = RegExp(r'Learn (\S+) per day').firstMatch(answer)!.group(1);
        expect(rate, isNotNull);

        await tester.tap(find.text('Keep as a finish date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Targets'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Needs $rate a day'), findsOneWidget);
      },
    );
  });

  group('Targets', () {
    // A target is a plan's `finishBy` now, so the section lists plans rather
    // than a map of its own — and it is read through `planTargetsProvider`, the
    // same numbers the plan screen shows.
    InMemoryPreferences withTarget({String id = 'shabbos-plan'}) =>
        InMemoryPreferences({
          PrefKeys.scoped(profile, PrefKeys.plans): jsonEncode(
            PlansConfig(
              plans: [
                LearningPlan(
                  id: id,
                  name: 'Shabbos',
                  unitsPerDay: 2,
                  startDay: Day.of(DateTime(2026, 1, 5)),
                  items: [
                    PlanItem(
                      id: '$id-1',
                      nodeId: 'shas.moed.shabbos',
                      finishBy: Day.of(DateTime(2026, 4, 11)),
                    ),
                  ],
                ),
              ],
            ).toJson(),
          ),
        });

    testWidgets('says so when there are none, and offers to work one out', (
      tester,
    ) async {
      await tester.pumpWidget(
        section(const TargetsSection(), memoryRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No finish dates yet'), findsOneWidget);
      // The affordance is a control now, not a sentence naming another route.
      expect(find.text('Work one out'), findsOneWidget);
    });

    testWidgets('and that offer moves to the Calculator tab', (tester) async {
      await tester.pumpWidget(
        app(
          const ReportScreen(section: ReportSection.targets),
          memoryRepository(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Work one out'));
      await tester.pumpAndSettle();

      expect(selectedTab(tester), ReportSection.calculator.index);
      expect(find.byType(CalculatorSection), findsOneWidget);
    });

    testWidgets('a target shows its date, its required pace and its verdict', (
      tester,
    ) async {
      final repo = memoryRepository();
      await repo.addEvent(done(2, id: 'a'));

      await tester.pumpWidget(
        section(
          const TargetsSection(),
          repo,
          prefs: withTarget(),
          now: DateTime(2026, 1, 10),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shabbos'), findsOneWidget);
      expect(find.textContaining('by 2026-04-11'), findsOneWidget);
      // 155 dapim over the 92 days from 10 January to 11 April inclusive is 1.68
      // a day, and a plan asks whole units — so 2, which is the number the plan
      // itself will demand. The old goal line showed 1.69 (rounded up from a
      // fraction), a rate no day could ever ask for.
      expect(find.textContaining('Needs 2 a day'), findsOneWidget);
      // 156, not 155: the one daf marked in this profile carries no plan id, so
      // it counts for the learner and not for the plan (`R2`). The number the
      // row shows is the plan's own remainder, which is the one its rate is for.
      expect(find.textContaining('156 left'), findsOneWidget);
    });

    testWidgets('a plan with no date is not in the list', (tester) async {
      // The section answers "what am I racing", and a plan that is not racing
      // anything has no row here — it is still on the Plans screen.
      final prefs = InMemoryPreferences({
        PrefKeys.scoped(profile, PrefKeys.plans): jsonEncode(
          const PlansConfig(
            plans: [
              LearningPlan(
                id: 'plain',
                name: 'Plain',
                unitsPerDay: 1,
                items: [PlanItem(id: 'plain-1', nodeId: 'shas.moed.shabbos')],
              ),
            ],
          ).toJson(),
        ),
      });
      await tester.pumpWidget(
        section(const TargetsSection(), memoryRepository(), prefs: prefs),
      );
      await tester.pumpAndSettle();

      expect(find.text('Plain'), findsNothing);
      expect(find.textContaining('No finish dates yet'), findsOneWidget);
    });

    testWidgets('a row is a link to the plan, not a second editor', (
      tester,
    ) async {
      // The date lives on the plan and is changed there. A report that could
      // rewrite a schedule would be the second editor this redesign exists to
      // avoid — so the row's only affordance is the chevron, and the tap's whole
      // job is `Routes.plan(id)`. (The navigation itself is covered by
      // `routes_test` and the plans list, which own the route table this unit
      // harness does not build.)
      await tester.pumpWidget(
        section(
          const TargetsSection(),
          memoryRepository(),
          prefs: withTarget(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      final row = tester.widget<InkWell>(
        find.ancestor(
          of: find.text('Shabbos'),
          matching: find.byType(InkWell),
        ),
      );
      expect(row.onTap, isNotNull);
    });
  });

  group('Chazara', () {
    // #46 — the tab the drawer's chazara row opens. #45 removed the screen that
    // row used to lead to, so these pin that the destination answers a question
    // rather than just drawing something.

    LearningEvent reviewed(int unit, String id, {int at = 5}) => LearningEvent(
      id: id,
      profileId: profile,
      nodeId: 'shas.moed.shabbos',
      unitIndex: unit,
      action: EventAction.reviewed,
      occurredAt: DateTime(2026, 1, at),
      loggedAt: DateTime(2026, 1, at),
    );

    testWidgets('says so when nothing has been gone back to', (tester) async {
      final repo = memoryRepository();
      await repo.addEvent(done(2, id: 'd2'));
      await tester.pumpWidget(section(const ChazaraSection(), repo));
      await tester.pumpAndSettle();

      // A learned daf nobody has returned to is the commonest state, and this
      // tab must present it as neither an achievement nor a deficit.
      expect(find.textContaining('Nothing chazara'), findsOneWidget);
    });

    testWidgets('lists a unit that has been gone back to, with its count', (
      tester,
    ) async {
      final repo = memoryRepository();
      await repo.addEvents([done(2, id: 'd2'), reviewed(2, 'r2')]);
      await tester.pumpWidget(section(const ChazaraSection(), repo));
      await tester.pumpAndSettle();

      // Learning is the first pass, so one review means **two** passes. Showing
      // the review count would disagree with the number on this unit's box and
      // with the sefer's bar, which both count passes.
      expect(find.text('2'), findsWidgets);
      expect(find.textContaining('Shabbos'), findsWidgets);
    });

    testWidgets('the most-returned unit comes first', (tester) async {
      final repo = memoryRepository();
      await repo.addEvents([
        done(2, id: 'd2'),
        reviewed(2, 'r2'),
        done(3, id: 'd3'),
        reviewed(3, 'r3'),
        reviewed(3, 'r3b', at: 6),
      ]);
      await tester.pumpWidget(section(const ChazaraSection(), repo));
      await tester.pumpAndSettle();

      // "What am I keeping up with?" is answered by order as much as by count.
      final counts = [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.data == '2' || t.data == '3') t.data,
      ];
      expect(counts.take(2), ['3', '2']);
    });
  });

  group('Siyumim', () {
    testWidgets('says so when there are none', (tester) async {
      await tester.pumpWidget(
        section(const SiyumimSection(), memoryRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No siyumim yet'), findsOneWidget);
    });

    testWidgets('a finished mesechta appears, and so does the seder above it', (
      tester,
    ) async {
      final repo = memoryRepository();
      // Shabbos is 156 units at offset 2, and it is the only leaf under Moed,
      // so finishing it is two siyumim: the mesechta and its seder.
      await repo.addEvents([
        for (var i = 0; i < 156; i++) done(i + 2, id: 'e$i'),
      ]);

      await tester.pumpWidget(section(const SiyumimSection(), repo));
      await tester.pumpAndSettle();

      expect(find.text('Shabbos'), findsOneWidget);
      expect(find.text('Moed'), findsOneWidget);
      // The count line is the section's own arithmetic, not the provider's.
      expect(find.textContaining('siyumim'), findsWidgets);
      // A siyum on a whole seder is marked as such rather than sitting in the
      // list looking like any other line — the section's whole reason to exist.
      // Asserted per row, because finishing this catalog's only mesechta
      // finishes every category above it too, so a bare count would pass on a
      // screen that put the suffix on all of them.
      ListTile row(String name) => tester.widget<ListTile>(
        find.ancestor(of: find.text(name), matching: find.byType(ListTile)),
      );
      expect(
        (row('Moed').subtitle! as Text).data,
        contains('everything underneath'),
      );
      expect(
        (row('Shabbos').subtitle! as Text).data,
        isNot(contains('everything underneath')),
      );
    });
  });

  group('Mefarshim', () {
    testWidgets('says so when nothing is learned', (tester) async {
      await tester.pumpWidget(
        section(const MefarshimSection(), memoryRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Nothing learned yet'), findsOneWidget);
    });

    testWidgets(
      'counts each layer separately, and the bar is relative to the biggest',
      (tester) async {
        final repo = memoryRepository();
        await repo.addEvents([
          done(2, id: 'a', layers: const [mainLayerId, 'rashi']),
          done(3, id: 'b', layers: const [mainLayerId, 'rashi']),
          done(4, id: 'c', layers: const [mainLayerId]),
        ]);

        await tester.pumpWidget(section(const MefarshimSection(), repo));
        await tester.pumpAndSettle();

        expect(
          find.text('3'),
          findsOneWidget,
          reason: 'the text, on all three',
        );
        expect(find.text('2'), findsOneWidget, reason: 'Rashi, on two of them');
        // `max` is computed in the section, from the same list it renders. A bar
        // over 1.0 throws in LinearProgressIndicator; one computed against a
        // constant would make every screen look full.
        final bars = tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .map((b) => b.value)
            .toList();
        expect(bars, containsAll(<double>[1.0, 2 / 3]));
      },
    );

    testWidgets('a stat row for a meforish since deleted is named, not a UUID', (
      tester,
    ) async {
      // The fallback that three files had each written for themselves, and that
      // only two of them got right. This section was one of the wrong ones: its
      // orElse produced `Layer(id: id, name: id)`.
      final repo = memoryRepository();
      await repo.addEvent(
        done(
          2,
          id: 'a',
          layers: const [mainLayerId, '4f3c1d9e-0000-4000-8000-000000000001'],
        ),
      );

      await tester.pumpWidget(section(const MefarshimSection(), repo));
      await tester.pumpAndSettle();

      expect(find.text('Deleted meforish'), findsOneWidget);
      expect(find.textContaining('4f3c1d9e'), findsNothing);
    });
  });
}
