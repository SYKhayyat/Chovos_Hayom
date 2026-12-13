import 'dart:convert';

import 'package:chovos_model/chovos_model.dart' as model;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../core/preferences.dart';
import 'providers.dart';

/// The profile's kinds of day: the table, and which days carry which.
///
/// The types are the model's own (`package:chovos_model`), not a copy. A plan's
/// `dayTypeAmounts` is keyed by a kind id, the ledger asks [DayKinds] what covers
/// a date, and both sides have to mean the same thing by "bein hazmanim" — which
/// is only guaranteed if there is one implementation of it, and that is the
/// package the command line also runs.
///
/// **What lives here is storage, nothing else.** The app's own `Day` and the
/// model's `Day` are both an ordinal since 1970-01-01, so the boundary is
/// [model.Day]`(day.ordinal)` and back — no calendar, no timezone, no
/// conversion rules to get wrong.
class DayKindsState {
  const DayKindsState({this.kinds = const [], this.assignments = const []});

  /// The kinds of day this profile has named. A `Kind` of target `day` is the
  /// only one this screen handles; the model's other targets exist for units and
  /// plans and are not part of the day sheet.
  final List<model.Kind> kinds;

  final List<model.DayKindAssignment> assignments;

  /// The kinds of day covering [day], by id.
  Set<String> onDay(Day day) => model.DayKinds(assignments).of(toModel(day));

  model.KindTable get table => model.KindTable(kinds);

  /// The kind's name, or the id when the profile has no such kind any more. A
  /// plan can still name a kind that was deleted, and a day sheet that renders
  /// that as an empty string would be showing a plan with a rule it cannot read.
  String nameOf(String id) => table[id]?.name ?? id;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'kinds': [for (final kind in kinds) kind.toJson()],
    'assignments': [for (final a in assignments) a.toJson()],
  };

  static DayKindsState fromJson(Map<String, dynamic> json) => DayKindsState(
    kinds: [
      for (final raw in (json['kinds'] as List<dynamic>? ?? const []))
        model.Kind.fromJson((raw as Map).cast<String, Object?>()),
    ],
    assignments: [
      for (final raw in (json['assignments'] as List<dynamic>? ?? const []))
        model.DayKindAssignment.fromJson((raw as Map).cast<String, Object?>()),
    ],
  );
}

/// The app's [Day] as the model's. Both are ordinals since 1970-01-01.
model.Day toModel(Day day) => model.Day(day.ordinal);

/// The model's [Day] as the app's.
Day fromModel(model.Day day) => Day(day.ordinal);

class DayKindsController extends Notifier<DayKindsState> {
  late String _profileId;

  @override
  DayKindsState build() {
    _profileId = ref.watch(activeProfileProvider);
    final raw = ref
        .read(appPreferencesProvider)
        .getString(PrefKeys.scoped(_profileId, PrefKeys.dayKinds));
    if (raw == null || raw.isEmpty) return const DayKindsState();
    try {
      return DayKindsState.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      // A profile whose kinds cannot be read must still open. The plans that
      // name a kind keep their rows — an unreadable kinds file loses the days
      // marked as that kind, not the plan's own instructions.
      return const DayKindsState();
    }
  }

  /// Names a new kind of day and returns it, or returns the existing kind with
  /// that name.
  ///
  /// Ids are derived from the name and the result is idempotent on purpose: a
  /// user who types "bein hazmanim" twice means one kind, and a second Kind with
  /// the same name would give the plan two rows that look identical and fire
  /// differently.
  Future<model.Kind> create(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('a kind needs a name');
    for (final kind in state.kinds) {
      if (kind.name == trimmed) return kind;
    }
    final kind = model.Kind(
      id: _idFor(trimmed),
      name: trimmed,
      target: model.KindTarget.day,
    );
    await _write(DayKindsState(kinds: [...state.kinds, kind], assignments: state.assignments));
    return kind;
  }

  /// Marks [from]..[to] as [kindId]. Assignments are **retroactive** (the model's
  /// ruling, `R15`): a kind is a statement about the world, so marking last
  /// week as bein hazmanim corrects last week rather than starting now.
  Future<void> assign(String kindId, Day from, {Day? to}) async {
    final start = toModel(from);
    final end = toModel(to ?? from);
    if (end < start) throw ArgumentError('the range ends before it starts');
    // Idempotent: the same range marked twice is one assignment, because a user
    // tapping a chip twice means "still that kind", not "twice as much of it".
    final existing = state.assignments.any(
      (a) => a.kindId == kindId && a.from == start && a.to == end,
    );
    if (!existing) {
      await _write(
        DayKindsState(
          kinds: state.kinds,
          assignments: [
            ...state.assignments,
            model.DayKindAssignment(kindId: kindId, from: start, to: end),
          ],
        ),
      );
    }
  }

  /// Unmarks [day] for [kindId], **splitting the range** it was part of.
  ///
  /// A week marked bein hazmanim with Tuesday unmarked has to come out as two
  /// ranges — Sunday..Monday and Wednesday..Shabbos — and not as a deleted week.
  /// Removing the whole assignment would be the easy implementation and the wrong
  /// one: the user tapped one day, and a range is one fact about seven days, not
  /// seven facts that can each be retracted alone.
  Future<void> unassign(String kindId, Day day) async {
    final target = toModel(day);
    final kept = <model.DayKindAssignment>[];
    var changed = false;
    for (final a in state.assignments) {
      if (a.kindId != kindId || !a.covers(target)) {
        kept.add(a);
        continue;
      }
      changed = true;
      if (a.from < target) {
        kept.add(
          model.DayKindAssignment(
            kindId: kindId,
            from: a.from,
            to: target.addDays(-1),
          ),
        );
      }
      if (a.to > target) {
        kept.add(
          model.DayKindAssignment(
            kindId: kindId,
            from: target.addDays(1),
            to: a.to,
          ),
        );
      }
    }
    if (changed) {
      await _write(DayKindsState(kinds: state.kinds, assignments: kept));
    }
  }

  /// Deletes a kind: its assignments leave, and any plan naming it is left with a
  /// row that no longer fires.
  ///
  /// This is the model's "a collapse, never a silent removal of a fact" — the
  /// plan's own instruction stays on disk so it can be seen and removed by its
  /// owner, instead of disappearing with the kind.
  Future<void> delete(String kindId) async {
    await _write(
      DayKindsState(
        kinds: [
          for (final kind in state.kinds)
            if (kind.id != kindId) kind,
        ],
        assignments: [
          for (final a in state.assignments)
            if (a.kindId != kindId) a,
        ],
      ),
    );
  }

  Future<void> _write(DayKindsState next) async {
    state = next;
    await ref
        .read(appPreferencesProvider)
        .setString(
          PrefKeys.scoped(_profileId, PrefKeys.dayKinds),
          jsonEncode(next.toJson()),
        );
  }

  /// A stable, readable id from the name: `bein hazmanim` -> `bein-hazmanim`.
  ///
  /// Readable because it ends up in a plan's JSON and in the command line, where
  /// a user may read it; stable because renaming a kind must not orphan the plans
  /// that name it — so the id is taken from the name **once**, at creation.
  static String _idFor(String name) {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'kind-${name.hashCode.abs()}' : slug;
  }
}

final dayKindsProvider = NotifierProvider<DayKindsController, DayKindsState>(
  DayKindsController.new,
);
