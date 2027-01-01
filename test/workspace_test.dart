import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/model/app_link.dart';
import 'package:palette/src/model/mini_app.dart';
import 'package:palette/src/runtime/manifest_validator.dart';
import 'package:palette/src/runtime/workspace.dart';
import 'package:palette/src/storage/palette_store.dart';

/// A counter, changed by [changes].
Map<String, Object?> counter([Map<String, Object?> changes = const {}]) => {
  'name': 'カウンター',
  'components': [
    {
      'id': 'root',
      'component': 'Column',
      'children': ['label', 'button'],
    },
    {
      'id': 'label',
      'component': 'Text',
      'text': {'@path': '/label'},
    },
    {
      'id': 'button',
      'component': 'Button',
      'child': 'label',
      'action': {
        'event': {'name': 'add'},
      },
    },
  ],
  'data': {'n': 0, 'seen': 0},
  'computed': {'/label': "state.n + ' 回'"},
  'handlers': {
    'add': [
      {'set': '/n', 'value': 'state.n + 1'},
      {'emit': 'added', 'value': '{count: state.n}'},
    ],
    'receive': [
      {'set': '/n', 'value': 'state.n + event.by'},
    ],
  },
  'outputs': [
    {
      'name': 'n',
      'label': '回数',
      'kind': 'value',
      'type': 'number',
      'path': '/n',
    },
    {
      'name': 'added',
      'label': '増えた',
      'kind': 'event',
      'type': 'record',
      'fields': {'count': 'number'},
    },
  ],
  'inputs': [
    {
      'name': 'n',
      'label': '回数',
      'kind': 'value',
      'type': 'number',
      'path': '/n',
    },
    {
      'name': 'seen',
      'label': '相手の回数',
      'kind': 'value',
      'type': 'number',
      'path': '/seen',
    },
    {
      'name': 'by',
      'label': '増やす',
      'kind': 'event',
      'type': 'record',
      'fields': {'by': 'number'},
      'handler': 'receive',
    },
  ],
  ...changes,
};

Future<List<String>> problemsOf(Map<String, Object?> manifest) async {
  try {
    await validateManifest(manifest);
    return const [];
  } on MiniAppFormatException catch (error) {
    return error.problems;
  }
}

void main() {
  group('validateManifest', () {
    test('accepts a sound app', () async {
      expect(await problemsOf(counter()), isEmpty);
    });

    Map<String, Object?> withText(Object text) => counter({
      'components': [
        {'id': 'root', 'component': 'Text', 'text': text},
      ],
    });
    Map<String, Object?> withSteps(List<Object?> steps) => counter({
      'handlers': {
        ...counter()['handlers']! as Map,
        'add': steps,
      }.cast<String, Object?>(),
    });

    final bad = <String, (Map<String, Object?>, String)>{
      'no name': (counter({'name': ''}), 'name'),
      'no components': (counter({'components': <Object?>[]}), 'components'),
      'a missing child': (
        counter({
          'components': [
            {
              'id': 'root',
              'component': 'Column',
              'children': ['ghost'],
            },
          ],
        }),
        'ghost',
      ),
      'an unknown component': (
        counter({
          'components': [
            {'id': 'root', 'component': 'Hologram'},
          ],
        }),
        'Hologram',
      ),
      'an unknown function': (
        withText({'@call': 'launch', 'args': <String, Object?>{}}),
        'launch',
      ),
      'an unknown path': (withText({'@path': '/typo'}), '/typo'),
      'an unknown handler': (
        counter({'handlers': <String, Object?>{}, 'inputs': <Object?>[]}),
        'add',
      ),
      'a broken expression': (
        counter({
          'computed': {'/label': 'state.n +'},
        }),
        'computed./label',
      ),
      'a write to a computed path': (
        withSteps([
          {'set': '/label', 'value': "'x'"},
        ]),
        '/label',
      ),
      'an unknown step': (
        withSteps([
          {'explode': '/n'},
        ]),
        'handlers.add[0]',
      ),
      'an unknown output': (
        withSteps([
          {'emit': 'nowhere', 'value': '1'},
        ]),
        'nowhere',
      ),
      'an unknown port type': (
        counter({
          'outputs': [
            {
              'name': 'x',
              'label': 'x',
              'kind': 'value',
              'type': 'blob',
              'path': '/n',
            },
          ],
        }),
        'outputs[0].type',
      ),
    };
    bad.forEach((name, entry) {
      test('reports $name', () async {
        final (manifest, mention) = entry;
        expect(await problemsOf(manifest), contains(contains(mention)));
      });
    });

    test('survives any shape of JSON', () async {
      for (final key in counter().keys) {
        for (final value in <Object?>[
          1,
          'x',
          [1],
          {'a': 1},
          [<String, Object?>{}],
          {
            'a': [<String, Object?>{}],
          },
        ]) {
          // Any outcome but a crash is fine: some values are valid.
          await problemsOf(counter({key: value}));
        }
      }
    });
  });

  group('links', () {
    late Workspace workspace;
    late MiniApp a;
    late MiniApp b;

    setUp(() {
      workspace = Workspace(MemoryStore());
      a = workspace.addApp(counter());
      b = workspace.addApp(counter());
    });

    int n(MiniApp app, [String key = 'n']) =>
        workspace.runtime(app.id).state[key]! as int;
    AppLink? connect(MiniApp from, String output, MiniApp to, String input) =>
        workspace.connect(
          fromApp: from.id,
          output: output,
          toApp: to.id,
          input: input,
        );

    test('a value link syncs at once and after each change', () {
      workspace.runtime(a.id).handle('add', {});
      connect(a, 'n', b, 'seen');
      expect(n(b, 'seen'), 1);
      workspace.runtime(a.id).data.set('/n', 9);
      expect(n(b, 'seen'), 9);
      expect(workspace.runtime(b.id).state['n'], 0);
    });

    test('an event link runs the handler with renamed fields', () {
      final link = connect(a, 'added', b, 'by')!;
      expect(link.mapping, {'by': 'count'});
      workspace.runtime(a.id)
        ..handle('add', {})
        ..handle('add', {});
      expect(n(b), 1 + 2);
      expect(workspace.runtime(b.id).state['label'], '3 回');
    });

    test('a value cannot run a handler, nor an app link to itself', () {
      expect(connect(a, 'n', b, 'by'), isNull);
      expect(connect(a, 'n', a, 'seen'), isNull);
    });

    test('a circle of values settles', () {
      connect(a, 'n', b, 'n');
      connect(b, 'n', a, 'n');
      workspace.runtime(b.id).handle('add', {});
      expect((n(a), n(b)), (1, 1));
    });

    test('a circle of events is stopped and reported', () async {
      final notices = <WorkspaceNotice>[];
      workspace.notices.listen(notices.add);
      final echo = counter({
        'handlers': {
          'add': <Object?>[],
          'receive': [
            {'set': '/n', 'value': 'state.n + 1'},
            {'emit': 'added', 'value': '{count: 1}'},
          ],
        },
      });
      final c = workspace.addApp(echo);
      final d = workspace.addApp(echo);
      connect(c, 'added', d, 'by');
      connect(d, 'added', c, 'by');
      workspace.runtime(c.id).handle('receive', {});
      await pumpEventQueue();
      expect(n(c) + n(d), lessThan(20));
      expect(
        notices.whereType<MessageNotice>().map((n) => n.text),
        contains(contains('循環')),
      );
    });

    test('changes inside a list reach a linked list', () {
      final list = counter({
        'data': {
          'n': 0,
          'seen': 0,
          'items': [
            {'done': false},
          ],
        },
        'outputs': [
          {
            'name': 'items',
            'label': '項目',
            'kind': 'value',
            'type': 'list',
            'path': '/items',
          },
        ],
        'inputs': [
          {
            'name': 'items',
            'label': '項目',
            'kind': 'value',
            'type': 'list',
            'path': '/items',
          },
        ],
        'handlers': {'add': <Object?>[]},
      });
      final c = workspace.addApp(list);
      final d = workspace.addApp(list);
      connect(c, 'items', d, 'items');
      workspace.runtime(c.id).data.set('/items/0/done', true);
      expect(workspace.runtime(d.id).data.get('/items/0/done'), true);
      workspace.runtime(c.id).data.set('/items/0/done', false);
      expect(workspace.runtime(d.id).data.get('/items/0/done'), false);
    });

    test('deleting an app removes its links', () {
      connect(a, 'n', b, 'seen');
      workspace.deleteApp(b.id);
      expect(workspace.links, isEmpty);
      workspace.runtime(a.id).handle('add', {});
      expect(n(a), 1);
    });

    test('changing an app keeps its data and drops links to lost ports', () {
      connect(a, 'n', b, 'seen');
      connect(a, 'added', b, 'by');
      workspace.runtime(a.id).data.set('/n', 5);
      final removed = workspace.updateApp(
        a.id,
        counter({
          'data': {'n': 0, 'seen': 'text now', 'extra': true},
          'outputs': (counter()['outputs']! as List).sublist(0, 1),
          'handlers': {'add': <Object?>[], 'receive': <Object?>[]},
        }),
      );
      expect(removed, 1);
      expect(workspace.links, hasLength(1));
      expect(
        workspace.runtime(a.id).state,
        allOf(
          containsPair('n', 5),
          containsPair('seen', 'text now'),
          containsPair('extra', true),
        ),
      );
    });

    test('reset puts the first data back', () {
      workspace.runtime(a.id).handle('add', {});
      workspace.resetData(a.id);
      expect(n(a), 0);
    });
  });

  test('a saved app that cannot be read is left in storage', () async {
    final store = MemoryStore();
    final first = Workspace(store);
    final good = first.addApp(counter());
    final bad = first.addApp(counter());
    await first.flush();
    store.documents['app.${bad.id}'] = '{"name": "broken';

    final second = Workspace(store);
    await second.load();
    expect(second.apps.map((a) => a.id), [good.id]);
    expect(second.unreadableCount, 1);
    second.addApp(counter());
    await second.flush();
    expect(store.documents['apps'], contains(bad.id));
  });
}
