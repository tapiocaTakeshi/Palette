import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/model/mini_app.dart';
import 'package:palette/src/runtime/manifest_validator.dart';
import 'package:palette/src/runtime/workspace.dart';
import 'package:palette/src/storage/palette_store.dart';

void main() {
  final samples = jsonDecode(
    File('assets/samples/samples.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final apps = (samples['apps']! as Map<String, Object?>)
      .cast<String, Map<String, Object?>>();

  for (final MapEntry(key: name, value: manifest) in apps.entries) {
    test('$name passes validation', () async {
      try {
        await validateManifest(manifest);
      } on MiniAppFormatException catch (error) {
        fail('$error');
      }
    });
  }

  test('buying things records them in the linked budget', () async {
    final store = MemoryStore();
    final workspace = Workspace(store);
    final shopping = workspace.addApp(apps['shopping']!);
    final budget = workspace.addApp(apps['budget']!);
    for (final (output, input) in [
      ('purchased', 'expense'),
      ('total', 'planned'),
    ]) {
      expect(
        workspace.connect(
          fromApp: shopping.id,
          output: output,
          toApp: budget.id,
          input: input,
        ),
        isNotNull,
      );
    }
    final shop = workspace.runtime(shopping.id);
    final money = workspace.runtime(budget.id);
    expect(money.state['planned'], 718);

    shop.handle('checkout', {});
    expect(shop.state['items'], hasLength(2));
    expect(money.state['planned'], 478);
    expect(money.state['remaining'], 50000 - 240);
    expect(
      (money.state['entries']! as List).single,
      containsPair('title', '牛乳'),
    );

    await workspace.flush();
    final reopened = Workspace(store);
    await reopened.load();
    expect(reopened.links, hasLength(2));
    expect(reopened.runtime(budget.id).state['remaining'], 49760);
  });
}
