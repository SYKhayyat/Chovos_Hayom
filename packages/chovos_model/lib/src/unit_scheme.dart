/// A sefer and the units it is paginated in.
///
/// **One truth and as many names as there are paginations.** The ledger indexes the finest unit the
/// sefer has: the amud for Bavli, the Vilna amud for Yerushalmi, the perek for Mishnayos. Every
/// coarser name — daf, perek — is derived here, and the map is data, not arithmetic, except where it
/// is exact.
class Sefer {
  Sefer({
    required this.id,
    required this.name,
    required this.unitName,
    required this.unitCount,
    this.groupingName,
    this.grouping,
  }) {
    if (unitCount < 1) throw ArgumentError('$id: unitCount must be positive');
    grouping?.validate(unitCount);
  }

  final String id;
  final String name;

  /// What the primary unit is called — "amud", "perek", "daf", "page".
  final String unitName;

  /// How many of it the sefer holds.
  final int unitCount;

  /// What the coarser derived unit is called, and the map to it, when there is one.
  final String? groupingName;
  final UnitMap? grouping;

  /// Amud 1 and 2 are daf 1; 3 and 4 are daf 2. Exact, so no table.
  int dafOf(int unit) {
    if (unitName == 'amud') return (unit + 1) ~/ 2;
    if (unitName == 'daf') return unit;
    throw StateError('$id has no daf: its unit is $unitName');
  }

  /// The primary units a daf covers, when the primary is finer than the daf.
  (int, int) primaryRangeOfDaf(int daf) {
    if (unitName == 'amud') return (2 * daf - 1, 2 * daf);
    if (unitName == 'daf') return (daf, daf);
    throw StateError('$id has no daf: its unit is $unitName');
  }

  /// The last primary unit before [boundary] changes, starting from [fromUnit].
  ///
  /// This is what a boundary amount asks for (`R25`): "the rest of this perek". A boundary the sefer
  /// does not have is a programming error, not a silent zero.
  int boundaryEnd(String boundary, int fromUnit) {
    if (boundary == groupingName && grouping != null) {
      final grouped = grouping!.ofUnit(fromUnit);
      return grouping!.lastOf(grouped, unitCount);
    }
    if (boundary == 'daf' && unitName == 'amud') {
      return 2 * dafOf(fromUnit);
    }
    if (boundary == unitName) return fromUnit;
    throw StateError('$id has no "$boundary" boundary (unit $unitName)');
  }

  /// How many primary units from [fromUnit] to the end of its [boundary].
  int boundaryRemaining(String boundary, int fromUnit) =>
      boundaryEnd(boundary, fromUnit) - fromUnit + 1;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'unitName': unitName,
        'unitCount': unitCount,
        if (groupingName != null) 'groupingName': groupingName,
        if (grouping != null) 'grouping': grouping!.toJson(),
      };

  factory Sefer.fromJson(Map<String, Object?> json) => Sefer(
        id: json['id'] as String,
        name: json['name'] as String,
        unitName: json['unitName'] as String,
        unitCount: json['unitCount'] as int,
        groupingName: json['groupingName'] as String?,
        grouping: json['grouping'] == null
            ? null
            : UnitMap.fromJson((json['grouping'] as Map).cast<String, Object?>()),
      );

  @override
  bool operator ==(Object other) =>
      other is Sefer &&
      other.id == id &&
      other.name == name &&
      other.unitName == unitName &&
      other.unitCount == unitCount &&
      other.groupingName == groupingName &&
      other.grouping == grouping;

  @override
  int get hashCode =>
      Object.hash(id, name, unitName, unitCount, groupingName, grouping);

  @override
  String toString() => 'Sefer($id, $unitCount $unitName)';
}

/// A total, monotonic map from a fine unit to a coarser one: the first primary unit of each coarser
/// unit, in order.
///
/// **The bigger-half rule lives here as data, not as arithmetic.** An amud that straddles a perek
/// boundary belongs to the perek that holds more of it; the map is authored once with that decision
/// already applied, so two people with the same catalog always see the same perakim, and the answer
/// never depends on when it is asked.
class UnitMap {
  UnitMap(List<int> starts) : starts = List.unmodifiable(starts) {
    if (starts.isEmpty) {
      throw ArgumentError('a unit map needs at least one unit');
    }
    if (starts.first != 1) {
      throw ArgumentError('a unit map starts at 1, not ${starts.first}');
    }
    for (var i = 1; i < starts.length; i++) {
      if (starts[i] <= starts[i - 1]) {
        throw ArgumentError('a unit map must ascend: ${starts[i - 1]} then ${starts[i]}');
      }
    }
  }

  /// 1-based first primary unit of each coarser unit.
  final List<int> starts;

  int get count => starts.length;

  /// The coarser unit a primary unit belongs to (1-based).
  int ofUnit(int unit) {
    if (unit < 1) throw RangeError.range(unit, 1, null, 'unit');
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= unit) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo + 1;
  }

  int firstOf(int grouped) {
    if (grouped < 1 || grouped > starts.length) {
      throw RangeError.range(grouped, 1, starts.length, 'grouped unit');
    }
    return starts[grouped - 1];
  }

  int lastOf(int grouped, int primaryCount) {
    if (grouped < 1 || grouped > starts.length) {
      throw RangeError.range(grouped, 1, starts.length, 'grouped unit');
    }
    return grouped == starts.length ? primaryCount : starts[grouped] - 1;
  }

  /// A map that does not start at 1, ascend, or fit the primary count is a data error at load — never
  /// a silent gap in a perek's bar.
  void validate(int primaryCount) {
    if (starts.last > primaryCount) {
      throw ArgumentError(
        'map reaches ${starts.last} but the sefer holds $primaryCount units',
      );
    }
  }

  Map<String, Object?> toJson() => {'starts': starts};

  factory UnitMap.fromJson(Map<String, Object?> json) => UnitMap([
        for (final v in json['starts'] as List<Object?>) v as int,
      ]);

  @override
  bool operator ==(Object other) =>
      other is UnitMap &&
      other.starts.length == starts.length &&
      Iterable<int>.generate(starts.length).every((i) => other.starts[i] == starts[i]);

  @override
  int get hashCode => Object.hashAll(starts);

  @override
  String toString() => 'UnitMap(${starts.length} units)';
}
