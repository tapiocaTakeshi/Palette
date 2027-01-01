import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/genui/blueprint.dart';
import 'package:palette/src/runtime/manifest_validator.dart';
import 'package:palette/src/runtime/workspace.dart';
import 'package:palette/src/storage/palette_store.dart';
import 'package:palette/src/ui/samples.dart';

void main() {
  final samples = Samples.fromJson(
    jsonDecode(File('assets/samples/samples.json').readAsStringSync())
        as Map<String, Object?>,
  );

  for (final MapEntry(key: name, value: manifest)
      in samples.manifests().entries) {
    test('$name passes validation', () => validateManifest(manifest));
  }

  test('what the model learns from has no mistakes', () {
    for (final example in samples.promptExamples) {
      expect(example['request'], isNotEmpty);
      expect(
        compileBlueprint(example['blueprint']! as Map<String, Object?>)
            .problems,
        isEmpty,
      );
    }
  });

  test('buying things records them in the linked budget', () async {
    final store = MemoryStore();
    final workspace = Workspace(store);
    samples.addTo(workspace);
    expect(workspace.links, hasLength(samples.links.length));
    String id(String name) =>
        workspace.apps.firstWhere((app) => app.name == name).id;
    final shop = workspace.runtime(id('買い物リスト'));
    final money = workspace.runtime(id('家計簿'));
    expect(money.state['planned__shown'], 718);

    shop.data.set('/items/0/done', true);
    shop.handle(
      shop.app.handlers.keys.firstWhere((name) => name.startsWith('button_')),
      {},
    );
    expect(shop.state['items'], hasLength(2));
    expect(money.state['planned__shown'], 478);
    expect(money.state['left'], 50000 - 240);
    expect(
      (money.state['expenses']! as List).single,
      containsPair('item', '牛乳'),
    );

    await workspace.flush();
    final reopened = Workspace(store);
    await reopened.load();
    expect(reopened.links, hasLength(samples.links.length));
    expect(reopened.runtime(id('家計簿')).state['left'], 49760);
  });
}
