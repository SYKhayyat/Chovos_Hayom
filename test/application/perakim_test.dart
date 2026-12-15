import 'package:chovos_hayom/application/perakim.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/data/catalog/json_perakim_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/repositories/perakim_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A table that is already loaded, so the checks below are about the provider
/// graph and not about reading an asset.
class _Fixed implements PerakimRepository {
  _Fixed(this.maps);

  final Map<String, PerekMap> maps;
  int loads = 0;

  @override
  Future<Map<String, PerekMap>> load() async {
    loads++;
    return maps;
  }
}

/// The provider layer for the perakim table: one read for the whole app, one
/// lookup per sefer, and null where there is no map.
void main() {
  // The one check below that reads the real asset needs the binding (an asset
  // bundle is a platform channel); the rest do not and are unaffected by it.
  TestWidgetsFlutterBinding.ensureInitialized();

  const node = CatalogNode(
    id: 'berachosShas',
    parentId: null,
    name: 'Berachos',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 2,
  );

  const maps = {
    'berachosShas': PerekMap(node: node, starts: [2, 13, 17, 26]),
  };

  /// The provider graph with the table replaced, so nothing touches an asset.
  Future<ProviderContainer> container(_Fixed repo) async {
    final c = ProviderContainer(
      overrides: [perakimRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    await c.read(perekMapsProvider.future);
    return c;
  }

  test('a sefer with a map gets it, and a sefer without one gets null', () async {
    final c = await container(_Fixed(maps));
    final berachos = c.read(perekMapProvider('berachosShas'));
    expect(berachos, isNotNull);
    expect(berachos!.starts, [2, 13, 17, 26]);
    expect(berachos.remainingFrom(17), 9, reason: 'dapim 17–25 is the third perek');
    expect(c.read(perekMapProvider('shekalimShas')), isNull);
  });

  test('and the file is read once, however many sefers ask', () async {
    final repo = _Fixed(maps);
    final c = await container(repo);
    c.read(perekMapProvider('berachosShas'));
    c.read(perekMapProvider('peahShas'));
    c.read(perekMapProvider('berachosShas'));
    expect(repo.loads, 1);
  });

  test('the bundled asset is in the bundle, not only on disk', () async {
    // The tests in `test/data` read the file with `dart:io`, which proves the file
    // exists. This proves the app can reach it at runtime: an asset missing from
    // the pubspec builds and passes every other test, and fails on the device.
    final repository = JsonPerakimRepository(catalog: JsonCatalogRepository());
    final loaded = await repository.load();
    expect(loaded, hasLength(74));
    expect(loaded['berachosShas']!.starts.take(3), [2, 13, 17]);
  });
}
