import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/perek_map.dart';
import 'providers.dart';

/// Where each sefer's perakim begin — the table `R18`/`R25` need to say
/// "finish the perek" instead of "N a day" (`F2`).
///
/// The concrete source is wired in `providers.dart`, the composition root, because
/// it reads an asset through a `data/` class and nothing else in `application/` is
/// allowed to (see `test/data/dependency_rule_test.dart`). Everything here is over
/// the `PerakimRepository` interface.
///
/// **Absent is the designed answer** for the five sefers the library could not
/// place, so a reader must fall back to a rate — never to `0`, which would read as
/// "asks nothing".
final perekMapsProvider = FutureProvider<Map<String, PerekMap>>(
  (ref) => ref.watch(perakimRepositoryProvider).load(),
);

/// One sefer's map, or null while the table loads and for a sefer it does not
/// have.
///
/// Auto-disposed like the other node-keyed families (`catalogNodeProvider`), and
/// for the same reason: the key is a node id, and every sefer a screen visits
/// would otherwise keep an element alive for the session.
final perekMapProvider = Provider.autoDispose.family<PerekMap?, String>((
  ref,
  nodeId,
) => ref.watch(perekMapsProvider).asData?.value[nodeId]);
