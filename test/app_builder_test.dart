import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/genui/app_builder.dart';
import 'package:palette/src/genui/blueprint.dart';
import 'package:palette/src/model/mini_app.dart';

import 'blueprint_test.dart' show blueprint, expenses, formula, value;

/// Answers with [replies] in turn, a few characters at a time.
class FakeGenerator implements TextGenerator {
  FakeGenerator(this.replies);

  final List<String> replies;
  final List<String> prompts = [];
  final List<String> grammars = [];
  final List<int> attempts = [];
  bool stopped = false;

  @override
  Stream<String> generate({
    required String system,
    required String prompt,
    required String grammar,
    int attempt = 0,
  }) async* {
    final reply = replies[prompts.length];
    prompts.add(prompt);
    grammars.add(grammar);
    attempts.add(attempt);
    for (var i = 0; i < reply.length; i += 20) {
      if (stopped) return;
      yield reply.substring(i, (i + 20).clamp(0, reply.length));
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  void stop() => stopped = true;

  @override
  Future<void> release() async {}
}

void main() {
  final good = blueprint(
    name: 'おやつ',
    lists: [expenses],
    screen: [
      {'block': 'form', 'of': 'expenses'},
      {'block': 'list', 'of': 'expenses'},
    ],
  );
  final bad = blueprint(
    name: 'おやつ',
    lists: [expenses],
    formulas: [formula('total', 'sum(expenses, cost)')],
  );
  final budget = MiniApp(
    id: 'budget',
    manifest: compileBlueprint(blueprint(name: '家計簿', lists: [expenses]))
        .manifest,
  );

  AppBuilder builder(FakeGenerator generator, {MiniApp? editing}) => AppBuilder(
    generator: generator,
    systemPrompt: 'system',
    others: [budget],
    editing: editing,
  );

  test('builds an app and reports progress', () async {
    final generator = FakeGenerator([jsonEncode(good)]);
    final progress = <BuildProgress>[];
    final app = await builder(generator)
        .request('おやつを記録したい', onProgress: progress.add);
    expect(app.manifest['name'], 'おやつ');
    expect(app.manifest['blueprint'], good);
    expect(app.links, isEmpty);
    expect(progress.last.name, 'おやつ');
    expect(progress.last.blocks, 2);
    // The model does not hear of apps the user did not bring up.
    expect(generator.prompts.single, isNot(contains('links')));
    expect(generator.grammars.single, isNot(contains('家計簿')));
  });

  test('links to the app the user names, whichever way fits', () async {
    for (final direction in ['send', 'receive']) {
      final generator = FakeGenerator([
        jsonEncode({
          ...good,
          'links': [
            {'app': '家計簿', 'direction': direction},
          ],
        }),
      ]);
      final app = await builder(generator).request('おやつを記録。家計簿とつないで');
      expect(generator.grammars.single, contains('家計簿'));
      expect(app.manifest['blueprint'], isNot(contains('links')));
      final link = app.links.single;
      expect(
        direction == 'send'
            ? (link.fromApp, link.toApp)
            : (link.toApp, link.fromApp),
        (null, 'budget'),
      );
      expect((link.output, link.input), ('expenses_added', 'expenses_add'));
    }
  });

  test('sends mistakes back once', () async {
    final generator = FakeGenerator([jsonEncode(bad), jsonEncode(good)]);
    final app = await builder(generator).request('おやつ');
    expect(generator.attempts, [0, 1]);
    expect(generator.prompts.last, contains('formula total'));
    expect(app.manifest['blueprint'], good);
  });

  test('uses what makes sense when the mistakes stay', () async {
    final generator = FakeGenerator([jsonEncode(bad), jsonEncode(bad)]);
    final app = await builder(generator).request('おやつ');
    expect(app.manifest['computed'], isNot(contains('/total')));
    expect(app.manifest['name'], 'おやつ');
  });

  test('prefers the reply with fewer mistakes', () async {
    final worse = blueprint(
      name: '二回目',
      formulas: [formula('a', 'nothing'), formula('b', 'nothing')],
    );
    final generator = FakeGenerator([jsonEncode(bad), jsonEncode(worse)]);
    final app = await builder(generator).request('おやつ');
    expect(app.manifest['name'], 'おやつ');
  });

  test('gives up when every reply is cut off', () async {
    final cut = jsonEncode(good).substring(0, 80);
    await expectLater(
      builder(FakeGenerator([cut, cut])).request('おやつ'),
      throwsA(isA<BuildException>()),
    );
  });

  test('a change starts from the app as it is', () async {
    final app = MiniApp(id: 'a', manifest: compileBlueprint(good).manifest);
    final changed = blueprint(values: [value('limit', 'number')]);
    final generator = FakeGenerator([jsonEncode(changed), jsonEncode(good)]);
    final subject = builder(generator, editing: app);
    await subject.request('上限をつけて');
    await subject.request('もとに戻して');
    expect(generator.prompts.first, contains(jsonEncode(good)));
    expect(generator.prompts.last, contains(jsonEncode(changed)));
  });

  test('a cancelled request throws and stops the model', () async {
    final generator = FakeGenerator([jsonEncode(good)]);
    final subject = builder(generator);
    final result = subject.request(
      'おやつ',
      onProgress: (progress) {
        if (progress.name != null) subject.dispose();
      },
    );
    await expectLater(result, throwsA(isA<BuildException>()));
    expect(generator.stopped, isTrue);
  });
}
