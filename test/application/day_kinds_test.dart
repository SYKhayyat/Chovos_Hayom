import 'package:chovos_hayom/application/day_kinds.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A kind of day is the app's extension point (`docs/SCHEDULE-MODEL.md` §2.3), so
/// what it has to get right is **precedence** and **membership**: which statement
/// wins, and which days a statement is about.
///
/// The failure this file is written against is the quiet one: an amount that is
/// stored, shown in the editor, and never fires — a setting the user believes is
/// in force. Every test below pins a case where that could happen.
void main() {
  final monday = Day.of(DateTime.utc(2026, 1, 19));

  DayInfo info(Day day) =>
      DayInfo(day: day, weekday: day.weekday, dayOfMonth: day.midnight.day);

  LearningPlan plan({
    WhenTable? when,
    int unitsPerDay = 10,
    Map<int, int> weekdayAmounts = const {},
    Map<Day, int> dateAmounts = const {},
    Map<String, int> dayTypeAmounts = const {},
  }) => LearningPlan(
    id: 'p',
    name: 'P',
    unitsPerDay: unitsPerDay,
    when:
        when ?? WhenTable.ofParts(weekdays: weekdayAmounts, dates: dateAmounts, kinds: dayTypeAmounts),
  );

  group('DayAmount and kinds of day', () {
    test('a day with no kind is the everyday amount', () {
      expect(DayAmount.of(plan(), info(monday)), 10);
    });

    test('a kind in force answers for the day', () {
      final p = plan(dayTypeAmounts: {'bein-hazmanim': 3});
      expect(DayAmount.of(p, info(monday), dayTypes: {'bein-hazmanim'}), 3);
    });

    test('a kind not in force changes nothing', () {
      final p = plan(dayTypeAmounts: {'bein-hazmanim': 3});
      expect(DayAmount.of(p, info(monday), dayTypes: {'yom-tov'}), 10);
      expect(DayAmount.of(p, info(monday)), 10);
    });

    test('a named date beats a kind of day', () {
      final p = plan(dateAmounts: {monday: 7}, dayTypeAmounts: {'x': 3});
      expect(DayAmount.of(p, info(monday), dayTypes: {'x'}), 7);
    });

    test('a weekday beats a kind of day', () {
      final p = plan(
        when: WhenTable.ofParts(weekdays: {DateTime.monday: 5}, kinds: {'x': 3}),
      );
      expect(DayAmount.of(p, info(monday), dayTypes: {'x'}), 5);
    });

    test('a kind beats the everyday amount', () {
      final p = plan(unitsPerDay: 10, dayTypeAmounts: {'x': 1});
      expect(DayAmount.of(p, info(monday), dayTypes: {'x'}), 1);
    });

    test('zero on a kind is a day off, not an absent row', () {
      final p = plan(dayTypeAmounts: {'yom-tov': 0});
      expect(DayAmount.of(p, info(monday), dayTypes: {'yom-tov'}), 0);
    });

    test('two kinds on one day: the last one the plan lists decides', () {
      // Not "the smallest", not "the first", not alphabetical. A plan already
      // answers "which of my rows speaks" by the order the user wrote them, and
      // answering differently here would make the editor's own order a lie.
      final p = plan(dayTypeAmounts: {'shabbos': 0, 'bein-hazmanim': 4});
      expect(DayAmount.of(p, info(monday), dayTypes: {'shabbos', 'bein-hazmanim'}), 4);

      final other = plan(dayTypeAmounts: {'bein-hazmanim': 4, 'shabbos': 0});
      expect(
        DayAmount.of(other, info(monday), dayTypes: {'shabbos', 'bein-hazmanim'}),
        0,
      );
    });

    test('a kind that is in force but has no row is nothing at all', () {
      // The row decides, not the kind: a plan that says nothing about bein
      // hazmanim keeps its everyday amount there.
      final p = plan(dayTypeAmounts: {'x': 3});
      expect(DayAmount.of(p, info(monday), dayTypes: {'y', 'z'}), 10);
    });
  });

  group('a plan carrying kinds of day', () {
    test('day type amounts survive a JSON round trip', () {
      final p = plan(dayTypeAmounts: {'bein-hazmanim': 3, 'yom-tov': 0});
      final back = LearningPlan.fromJson(p.toJson());
      expect(back.when.byDayType, {'bein-hazmanim': 3, 'yom-tov': 0});
      expect(back, p);
    });

    test('a plan with none writes no key, and reads back empty', () {
      expect(plan().toJson().containsKey('dayTypeAmounts'), isFalse);
      expect(LearningPlan.fromJson(plan().toJson()).when.byDayType, isEmpty);
    });

    test('a negative amount is refused rather than clamped', () {
      expect(
        () => LearningPlan.fromJson({
          'id': 'p',
          'name': 'P',
          'dayTypeAmounts': {'x': -1},
        }),
        throwsFormatException,
      );
    });

    test('an empty kind name is refused', () {
      expect(
        () => LearningPlan.fromJson({
          'id': 'p',
          'name': 'P',
          'dayTypeAmounts': {'': 2},
        }),
        throwsFormatException,
      );
    });

    test('changing a date amount keeps the day type amounts', () {
      // The bug this pins: a copy that rebuilds a plan from the fields one
      // screen happens to edit, and drops the rest on the floor.
      final p = plan(dayTypeAmounts: {'x': 3});
      expect(p.withDates(const {}).when.byDayType, {'x': 3});
    });
  });

  group('the profile keeps the kinds and the days', () {
    late InMemoryPreferences prefs;
    late ProviderContainer container;

    setUp(() {
      prefs = InMemoryPreferences({PrefKeys.activeProfileId: 'me'});
      container = ProviderContainer(
        overrides: [appPreferencesProvider.overrideWithValue(prefs)],
      );
    });

    tearDown(() => container.dispose());

    test('a kind is created once, however many times it is named', () async {
      final controller = container.read(dayKindsProvider.notifier);
      final first = await controller.create('bein hazmanim');
      final again = await controller.create('bein hazmanim');
      expect(again.id, first.id);
      expect(container.read(dayKindsProvider).kinds, hasLength(1));
      expect(first.id, 'bein-hazmanim');
      expect(first.target.name, 'day');
    });

    test('marking a past range covers it — a kind is about the world', () async {
      final controller = container.read(dayKindsProvider.notifier);
      final kind = await controller.create('bein hazmanim');
      await controller.assign(kind.id, monday - 7, to: monday - 1);
      expect(container.read(dayKindsProvider).onDay(monday - 3), {kind.id});
      expect(container.read(dayKindsProvider).onDay(monday), isEmpty);
    });

    test('the same range marked twice is one assignment', () async {
      final controller = container.read(dayKindsProvider.notifier);
      final kind = await controller.create('x');
      await controller.assign(kind.id, monday);
      await controller.assign(kind.id, monday);
      expect(container.read(dayKindsProvider).assignments, hasLength(1));
    });

    test('unmarking one day leaves the rest of the range alone', () async {
      final controller = container.read(dayKindsProvider.notifier);
      final kind = await controller.create('x');
      await controller.assign(kind.id, monday, to: monday + 6);
      await controller.unassign(kind.id, monday + 2);
      final state = container.read(dayKindsProvider);
      expect(state.onDay(monday), {kind.id});
      expect(state.onDay(monday + 2), isEmpty);
      expect(state.onDay(monday + 6), {kind.id});
    });

    test('the kinds survive a restart', () async {
      final kind = await container.read(dayKindsProvider.notifier).create('x');
      await container.read(dayKindsProvider.notifier).assign(kind.id, monday);

      final reopened = ProviderContainer(
        overrides: [appPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(reopened.dispose);
      expect(reopened.read(dayKindsProvider).onDay(monday), {kind.id});
    });

    test('another profile does not see them', () async {
      final kind = await container.read(dayKindsProvider.notifier).create('x');
      await container.read(dayKindsProvider.notifier).assign(kind.id, monday);

      final other = ProviderContainer(
        overrides: [appPreferencesProvider.overrideWithValue(prefs)],
      );
      await other.read(activeProfileProvider.notifier).setProfile('someone-else');
      addTearDown(other.dispose);
      expect(other.read(dayKindsProvider).kinds, isEmpty);
    });

    test('a kind whose days are unreadable costs the days, not the plans', () async {
      // A corrupt kinds blob must not take the plan screen with it: the plans
      // keep their rows, and the days that carried a kind read as ordinary days.
      prefs.setString(PrefKeys.scoped('me', PrefKeys.dayKinds), '{not json');
      final reopened = ProviderContainer(
        overrides: [appPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(reopened.dispose);
      expect(reopened.read(dayKindsProvider).kinds, isEmpty);
      expect(reopened.read(dayKindsProvider).onDay(monday), isEmpty);
    });

    test('deleting a kind takes its days and leaves the name readable', () async {
      final controller = container.read(dayKindsProvider.notifier);
      final kind = await controller.create('bein hazmanim');
      await controller.assign(kind.id, monday);
      await controller.delete(kind.id);
      final state = container.read(dayKindsProvider);
      expect(state.kinds, isEmpty);
      expect(state.onDay(monday), isEmpty);
      // A plan still naming it must render something, not an empty string.
      expect(state.nameOf(kind.id), kind.id);
    });
  });
}
