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

  /// Learned now, over the whole log.
  bool isDone(String seferId, int unit) {
    var done = false;
    for (final m in forUnit(seferId, unit)) {
      if (m.kind == MarkKind.undone) {
        done = false;
      } else if (m.isLearning) {
        done = true;
      }
    }
    return done;
  }

  /// Learned now, for one plan.
  bool isDoneFor(String planId, String seferId, int unit) {
    var done = false;
    for (final m in forUnit(seferId, unit)) {
      if (m.planId != planId) continue;
      if (m.kind == MarkKind.undone) {
        done = false;
      } else if (m.isLearning) {
        done = true;
      }
    }
    return done;
  }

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

  /// How many passes (learning + reviews) a unit has had, over the whole log.
  int passes(String seferId, int unit) =>
      forUnit(seferId, unit).where((m) => m.isLearning).length;

  int passesFor(String planId, String seferId, int unit) => forUnit(seferId, unit)
      .where((m) => m.planId == planId && m.isLearning)
      .length;

  /// The most recent learning mark on a unit, over the whole log.
  Day? lastLearnedDay(String seferId, int unit) {
    Day? last;
    for (final m in forUnit(seferId, unit)) {
      if (m.isLearning) last = m.day;
    }
    return last;
  }

  /// The most recent learning mark on a unit **for a plan** — the input to a review window (R20).
  Day? lastLearnedDayFor(String planId, String seferId, int unit) {
    Day? last;
    for (final m in forUnit(seferId, unit)) {
      if (m.planId == planId && m.isLearning) last = m.day;
    }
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

