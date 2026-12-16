import 'day.dart';

/// What a mark records. `reviewed` is a pass over a unit already learned; `undone` cancels the last
/// `done`, and neither deletes anything — the log is append-only.
enum MarkKind { done, undone, reviewed }

/// The primary text of any unit — always present, and required by default so that progress recorded
/// before there were mefarshim stays complete.
const mainLayerId = 'main';

/// One thing that happened, on one day, in one unit.
///
/// **Three things this event carries that a plan never needs and the log always does.**
/// `provenance` (`planId`) is the only one the plan reads, and it is **membership**, not a label
/// (`R2`): a mark with no plan id is a record of learning and never clears a plan row. [layers] says
/// *what inside the unit* was marked — the text, or one mefarshim — because a learner marks Rashi
/// today and Tosafos tomorrow and the unit is not done until its required layers are (`F11`'s "last
/// word wins" applies per layer). [batchId] ties the marks of one bulk action together, so that action
/// stays undoable durably rather than through a snackbar that has gone. Both are facts about how the
/// event was written, not derived state, so the log stays the truth.
class Mark {
  const Mark({
    required this.id,
    required this.seq,
    required this.seferId,
    required this.unit,
    required this.day,
    required this.kind,
    this.layers = const [mainLayerId],
    this.planId,
    this.batchId,
    this.durationMin,
    this.haara,
    this.loggedAt,
  });

  final String id;

  /// Total order for events logged "at the same time". The log is a list; this is what makes replay
  /// deterministic without a clock.
  final int seq;

  final String seferId;
  final int unit;
  final Day day;
  final MarkKind kind;

  /// Which layers of the unit this mark says something about — `main` for the text alone.
  ///
  /// A mark names the layers **it** touches, so un-marking Rashi leaves the text learned. That is
  /// why this is a list on the event rather than a map on the unit: the log is a sequence of
  /// statements, and each one says what it is about.
  final List<String> layers;

  final String? planId;

  /// The bulk action that wrote this mark, when one did. Every mark of one "finish all" shares an
  /// id, so the undo of that action is derived from the log rather than remembered in the UI.
  final String? batchId;
  final int? durationMin;
  final String? haara;
  final DateTime? loggedAt;

  bool get isLearning => kind == MarkKind.done || kind == MarkKind.reviewed;

  Map<String, Object?> toJson() => {
        'id': id,
        'seq': seq,
        'seferId': seferId,
        'unit': unit,
        'day': day.toString(),
        'kind': kind.name,
        // Written only when it says more than the default, so a file of plain marks is the file it
        // always was and an old backup reads unchanged.
        if (!(layers.length == 1 && layers.first == mainLayerId)) 'layers': layers,
        if (planId != null) 'planId': planId,
        if (batchId != null) 'batchId': batchId,
        if (durationMin != null) 'durationMin': durationMin,
        if (haara != null) 'haara': haara,
        if (loggedAt != null) 'loggedAt': loggedAt!.toUtc().toIso8601String(),
      };

  factory Mark.fromJson(Map<String, Object?> json) => Mark(
        id: json['id'] as String,
        seq: json['seq'] as int,
        seferId: json['seferId'] as String,
        unit: json['unit'] as int,
        day: Day.parse(json['day'] as String),
        kind: MarkKind.values.firstWhere(
          (k) => k.name == json['kind'],
          orElse: () => throw FormatException('unknown mark kind: ${json['kind']}'),
        ),
        layers: [
          for (final layer in (json['layers'] as List<Object?>? ?? const [mainLayerId]))
            layer as String,
        ],
        planId: json['planId'] as String?,
        batchId: json['batchId'] as String?,
        durationMin: json['durationMin'] as int?,
        haara: json['haara'] as String?,
        loggedAt: json['loggedAt'] == null
            ? null
            : DateTime.parse(json['loggedAt'] as String),
      );

  @override
  bool operator ==(Object other) => other is Mark && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Mark(${kind.name} $seferId:$unit @$day, plan: ${planId ?? '-'})';
}

/// A (sefer, unit) pair. The ledger's key.
typedef UnitRef = (String, int);

/// The log, folded twice — once over everything, once per plan.
///
/// **Both folds exist because membership is not the same question as progress.** The whole-log fold
/// answers "is this unit learned" (the tree, the bar, the sefer's progress); the per-plan fold answers
/// "did I do what *this plan* asked" (R2). A manual mark appears in the first and never in the second.
class Log {
  Log(Iterable<Mark> marks) : marks = List.unmodifiable(_sorted(marks));

  final List<Mark> marks;

  /// Append order is [Mark.seq]. `loggedAt` is metadata — the backup reminder reads it — and mixing it
  /// into the comparator would make the order depend on which marks happen to carry a timestamp.
  static List<Mark> _sorted(Iterable<Mark> marks) {
    final out = [...marks];
    out.sort((a, b) => a.seq.compareTo(b.seq));
    return out;
  }

  static final Log empty = Log(const []);
  Log append(Mark mark) => Log([...marks, mark]);

  Iterable<Mark> forUnit(String seferId, int unit) =>
      marks.where((m) => m.seferId == seferId && m.unit == unit);

  Iterable<Mark> forPlan(String planId) => marks.where((m) => m.planId == planId);

  /// Learned now, over the whole log — **any layer left learned means learned** (`F11`).
  ///
  /// The last word is per layer, not per unit: un-ticking Rashi on a daf that is otherwise learned
  /// leaves the daf learned, and a boolean that the whole unit went with it would make the grid
  /// draw an empty daf the moment a mefarshim came off.
  bool isDone(String seferId, int unit) =>
      completedLayers(seferId, unit).isNotEmpty;

  /// Learned now, for one plan (`R2`: a tick belongs to the plan that asked for it).
  ///
  /// Two questions, and both must hold: the unit is learned now, and this plan has a `done` mark on
  /// it. Asking only the second question — "is the plan's most recent mark a `done`" — would report
  /// a plan as owing a unit it had already learned the day a different layer of that unit was
  /// un-ticked, which is the same mistake [isDone] used to make one level up.
  bool isDoneFor(String planId, String seferId, int unit) =>
      isDone(seferId, unit) &&
      forUnit(seferId, unit).any((m) => m.planId == planId && m.kind == MarkKind.done);

  /// **Which layers of a unit are learned now**, over the whole log — the text, one mefarshim, or
  /// both.
  ///
  /// **The last word on a layer is what counts** (`F11`), and it counts per layer: a `done` adds the
  /// layers it names and an `undone` removes them, in append order. So marking the daf with Rashi and
  /// then un-marking Rashi leaves the text learned — which is the whole point of recording layers at
  /// all, and the reason a per-unit boolean cannot answer this.
  Set<String> completedLayers(String seferId, int unit) {
    final out = <String>{};
    for (final m in forUnit(seferId, unit)) {
      if (m.kind == MarkKind.undone) {
        out.removeAll(m.layers);
      } else if (m.isLearning) {
        out.addAll(m.layers);
      }
    }
    return out;
  }

  /// Every unit of [seferId] that has something learned, with the layers learned on it.
  ///
  /// What a grid draws: a unit with the text alone is half-filled where the sefer requires mefarshim,
  /// and full where it requires the text alone — so this is the layer-aware progress the tree shows,
  /// derived on demand and never stored (`R10`).
  Map<int, Set<String>> completedLayersIn(String seferId) {
    final out = <int, Set<String>>{};
    for (final m in marks) {
      if (m.seferId != seferId) continue;
      final unit = out.putIfAbsent(m.unit, () => <String>{});
      if (m.kind == MarkKind.undone) {
        unit.removeAll(m.layers);
      } else if (m.isLearning) {
        unit.addAll(m.layers);
      }
    }
    out.removeWhere((_, layers) => layers.isEmpty);
    return out;
  }

  /// How many **done** ticks a unit still carries, counting every plan and the grid.
  ///
  /// Not "how many marks were ever written": an un-tick takes its pass back, and it takes it from
  /// **the day the un-tick names** rather than from the most recent one — a tick can be made for a
  /// past day, so an un-tick is a statement about a particular day. A day that still holds a tick
  /// survives; a day that runs out loses the entry rather than going negative.
  ///
  /// **A review is not a pass.** A review restarts the interval a unit is due on (`R20`) — that is
  /// what [lastLearnedDay] answers — but it is not another asking of the plan's units, and counting
  /// it as one would make the day sheet believe a plan had done work it had only re-read.
  int passes(String seferId, int unit) => _passesInForce(forUnit(seferId, unit));

  /// The same question **for one plan** (`R2`: a tick belongs to the plan that asked for it).
  ///
  /// One rule separates it from [passes]: a unit that is no longer learned at all belongs to no
  /// plan, so the plan's count starts over — its earlier passes are wiped, not merely reduced. The
  /// whole-log count does not wipe, because the work really was recorded; the plan count does,
  /// because the plan's claim on it is gone.
  int passesFor(String planId, String seferId, int unit) =>
      _passesInForce(forUnit(seferId, unit), planId: planId);

  /// Done ticks **before [day]**, in force, for one plan — the count a day sheet may use to say
  /// "already done, on an earlier day".
  ///
  /// Strictly earlier, not "not this day": a mark dated in the future has not happened yet, and a
  /// past day's sheet that counted it would be reading today's work as last week's.
  int passesBeforeFor(String planId, String seferId, int unit, Day day) {
    var count = 0;
    for (final mark in forUnit(seferId, unit)) {
      if (mark.planId != planId) continue;
      if (mark.day >= day) continue;
      switch (mark.kind) {
        case MarkKind.done:
          count++;
        case MarkKind.undone:
          if (count > 0) count--;
        case MarkKind.reviewed:
          break;
      }
    }
    return count;
  }

  /// Done ticks on **one day**, in force — the per-day twin of [passes].
  ///
  /// The day sheet asks this per row: a plan that asks for a unit three times has three rows for
  /// it, and the second pass is satisfied by a second tick *today*, not by any tick ever. An
  /// un-tick naming that day takes its pass back the way it does in [passes].
  int passesOn(String seferId, int unit, Day day) =>
      _passesOn(forUnit(seferId, unit), day);

  /// The same question for one plan (`R2`).
  int passesOnFor(String planId, String seferId, int unit, Day day) =>
      _passesOn(forUnit(seferId, unit), day, planId: planId);

  int _passesOn(Iterable<Mark> marks, Day day, {String? planId}) {
    var count = 0;
    for (final mark in marks) {
      if (mark.day != day) continue;
      if (planId != null && mark.planId != planId) continue;
      switch (mark.kind) {
        case MarkKind.done:
          count++;
        case MarkKind.undone:
          if (count > 0) count--;
        case MarkKind.reviewed:
          break;
      }
    }
    return count;
  }

  /// Done ticks in force, folded in append order.
  int _passesInForce(Iterable<Mark> marks, {String? planId}) {
    final layers = <String>{};
    final byDay = <Day, int>{};
    for (final mark in marks) {
      final mine = planId == null || mark.planId == planId;
      switch (mark.kind) {
        case MarkKind.done:
          layers.addAll(mark.layers);
          if (mine) byDay[mark.day] = (byDay[mark.day] ?? 0) + 1;
        case MarkKind.undone:
          layers.removeAll(mark.layers);
          if (mine) {
            final left = byDay[mark.day];
            if (left != null) {
              if (left <= 1) {
                byDay.remove(mark.day);
              } else {
                byDay[mark.day] = left - 1;
              }
            }
          }
          if (planId != null && layers.isEmpty) byDay.clear();
        case MarkKind.reviewed:
          break;
      }
    }
    return byDay.values.fold(0, (a, b) => a + b);
  }

  /// The day the unit was last **learned** — a `done` mark — or null if it is not learned now.
  ///
  /// Null for an un-learned unit even though the log still holds the `done`: an un-tick takes the
  /// date back with the tick, and a date left behind would date a siyum or a cumulative line to work
  /// that was withdrawn. A review does **not** move this — it is [lastLearningDay]'s job — because
  /// "when did I learn this" and "when did I last see it" are different questions (`R20`).
  Day? lastDoneDay(String seferId, int unit) =>
      _lastDay(forUnit(seferId, unit), where: (m) => m.kind == MarkKind.done);

  /// The day the unit was last learned **or reviewed** — the age a review window counts from, which
  /// is why a review restarts it (`R20`).
  Day? lastLearningDay(String seferId, int unit) =>
      _lastDay(forUnit(seferId, unit), where: (m) => m.isLearning);

  /// [lastDoneDay] for one plan (`R2`).
  Day? lastDoneDayFor(String planId, String seferId, int unit) => _lastDay(
    forUnit(seferId, unit),
    where: (m) => m.planId == planId && m.kind == MarkKind.done,
  );

  /// [lastLearningDay] for one plan — the input to a review window (`R20`).
  Day? lastLearningDayFor(String planId, String seferId, int unit) => _lastDay(
    forUnit(seferId, unit),
    where: (m) => m.planId == planId && m.isLearning,
  );

  /// The most recent matching mark's day, or null when nothing matches **or the unit is not learned
  /// now** — one rule for all four questions above, since an un-learned unit has no dates at all.
  Day? _lastDay(Iterable<Mark> marks, {required bool Function(Mark) where}) {
    Day? last;
    final layers = <String>{};
    for (final m in marks) {
      if (m.kind == MarkKind.undone) {
        layers.removeAll(m.layers);
      } else if (m.isLearning) {
        layers.addAll(m.layers);
      }
      if (where(m)) last = m.day;
    }
    // The same per-layer rule `isDone` applies, folded here because these helpers already walk the
    // marks: a daf whose Rashi came off is still learned.
    if (layers.isEmpty) return null;
    return last;
  }

  /// A manual mark on this unit, on this day — the one a plan row can show as
  /// "recorded, not counted for this plan".
  /// The last word on a unit for one day, in append order — because `any` is the wrong fold here:
  /// done, then undone, then done reads as done, and done then undone reads as undone. A button that
  /// adds a mark must be able to take its own mark back.
  MarkKind? _lastOnDay(
    String seferId,
    int unit,
    Day day, {
    required bool Function(Mark) where,
  }) {
    MarkKind? last;
    for (final m in forUnit(seferId, unit)) {
      if (m.day != day || !where(m)) continue;
      last = m.kind;
    }
    return last;
  }

  /// Recorded with no plan attached — the row the day sheet turns into "recorded, not counted for
  /// this plan" (`R2`, `L1`).
  bool recordedOn(String seferId, int unit, Day day) {
    final last = _lastOnDay(seferId, unit, day, where: (m) => m.planId == null);
    return last != null && last != MarkKind.undone;
  }

  bool doneOnFor(String planId, String seferId, int unit, Day day) {
    final last = _lastOnDay(seferId, unit, day, where: (m) => m.planId == planId);
    return last == MarkKind.done || last == MarkKind.reviewed;
  }

  /// Counted for this plan on an **earlier** day. `day < this day` rather than `!= day`, so reading a
  /// past day's sheet never sees a mark that had not happened yet.
  bool doneElsewhereFor(String planId, String seferId, int unit, Day day) => forUnit(
        seferId,
        unit,
      ).any((m) => m.planId == planId && m.isLearning && m.day < day);

  /// Learned for a plan **as of a day**, so a past day sheet can be read as it was.
  ///
  /// Position is a fold over marks dated on or before the day being looked at — otherwise a day in
  /// the past would be rendered from today's position and would show the wrong rows.
  bool isDoneForOn(String planId, String seferId, int unit, Day asOf) {
    var done = false;
    for (final m in forUnit(seferId, unit)) {
      if (m.planId != planId || m.day > asOf) continue;
      if (m.kind == MarkKind.undone) {
        done = false;
      } else if (m.isLearning) {
        done = true;
      }
    }
    return done;
  }

  /// The first unit in [start]..[end] not learned for [planId] on or before [asOf], or null when
  /// they all are.
  int? firstUndoneFor(
    String planId,
    String seferId,
    int start,
    int end, {
    Day? asOf,
  }) {
    for (var u = start; u <= end; u++) {
      final done = asOf == null
          ? isDoneFor(planId, seferId, u)
          : isDoneForOn(planId, seferId, u, asOf);
      if (!done) return u;
    }
    return null;
  }

  Map<String, Object?> toJson() => {'marks': [for (final m in marks) m.toJson()]};

  factory Log.fromJson(Map<String, Object?> json) => Log([
        for (final raw in (json['marks'] as List<Object?>? ?? const []))
          Mark.fromJson((raw as Map).cast<String, Object?>()),
      ]);
}

