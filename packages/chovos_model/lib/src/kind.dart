import 'day.dart';

/// What a [Kind] classifies. One table, three targets — and a kind can never be used where a kind of
/// another target belongs, so "yom tov" cannot be a plan kind by accident.
enum KindTarget { day, unit, plan }

/// A set the user named and assigned things to.
///
/// This is the model's extension mechanism: where the app would otherwise ship an enum of the user's
/// vocabulary, it ships a kind and a way to mark membership. "Bein hazmanim" is a kind because no two
/// yeshivos define it alike; "catch-up / slide / ignore" is an enum because the arithmetic is the
/// app's.
class Kind {
  const Kind({
    required this.id,
    required this.name,
    required this.target,
    this.colour,
  });

  final String id;
  final String name;
  final KindTarget target;
  final String? colour;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'target': target.name,
        if (colour != null) 'colour': colour,
      };

  factory Kind.fromJson(Map<String, Object?> json) => Kind(
        id: json['id'] as String,
        name: json['name'] as String,
        target: KindTarget.values.firstWhere(
          (t) => t.name == json['target'],
          orElse: () => throw FormatException('unknown kind target: ${json['target']}'),
        ),
        colour: json['colour'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      other is Kind &&
      other.id == id &&
      other.name == name &&
      other.target == target &&
      other.colour == colour;

  @override
  int get hashCode => Object.hash(id, name, target, colour);

  @override
  String toString() => 'Kind($id, $name, ${target.name})';
}

class KindTable {
  KindTable([Iterable<Kind> kinds = const []])
      : _byId = {for (final k in kinds) k.id: k};

  final Map<String, Kind> _byId;

  Kind? operator [](String id) => _byId[id];

  bool get isEmpty => _byId.isEmpty;

  Iterable<Kind> ofTarget(KindTarget target) =>
      _byId.values.where((k) => k.target == target);

  List<Kind> get all => List.unmodifiable(_byId.values);

  List<Map<String, Object?>> toJson() => [for (final k in _byId.values) k.toJson()];

  factory KindTable.fromJson(List<Object?> json) => KindTable([
        for (final raw in json) Kind.fromJson((raw as Map).cast<String, Object?>()),
      ]);
}

/// A day marked as a kind of day, over an inclusive range. A single day is `from == to`.
///
/// **Day-kind assignments are retroactive, deliberately.** A kind is a statement about the world
/// ("that week was bein hazmanim"), so marking it later corrects the past. A rule row is a statement
/// about intent, so it is versioned instead (`Rule.from`/`to`). The world is corrected; intent is
/// versioned.
class DayKindAssignment {
  const DayKindAssignment({
    required this.kindId,
    required this.from,
    required this.to,
  });

  final String kindId;
  final Day from;
  final Day to;

  bool covers(Day day) => day >= from && day <= to;

  Map<String, Object?> toJson() => {
        'kindId': kindId,
        'from': from.toString(),
        'to': to.toString(),
      };

  factory DayKindAssignment.fromJson(Map<String, Object?> json) => DayKindAssignment(
        kindId: json['kindId'] as String,
        from: Day.parse(json['from'] as String),
        to: Day.parse(json['to'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is DayKindAssignment &&
      other.kindId == kindId &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(kindId, from, to);
}

/// The profile's day kinds, as assignments. A day may carry more than one.
class DayKinds {
  const DayKinds([this.assignments = const []]);

  final List<DayKindAssignment> assignments;

  Set<String> of(Day day) => {
        for (final a in assignments)
          if (a.covers(day)) a.kindId,
      };

  DayKinds plus(DayKindAssignment a) => DayKinds([...assignments, a]);

  /// Deleting a kind is a **collapse**: its assignments leave, and the plans that name it are left
  /// with inert rules the caller must report — never a silent removal of a fact.
  DayKinds withoutKind(String kindId) =>
      DayKinds([for (final a in assignments) if (a.kindId != kindId) a]);

  List<Map<String, Object?>> toJson() => [for (final a in assignments) a.toJson()];

  factory DayKinds.fromJson(List<Object?> json) => DayKinds([
        for (final raw in json)
          DayKindAssignment.fromJson((raw as Map).cast<String, Object?>()),
      ]);
}
