import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/genui/blueprint.dart';
import 'package:palette/src/runtime/manifest_validator.dart';
import 'package:palette/src/runtime/mini_app_runtime.dart';
import 'package:palette/src/runtime/workspace.dart';
import 'package:palette/src/storage/palette_store.dart';

Map<String, Object?> value(
  String name,
  String type, {
  String start = '',
  List<String>? options,
}) => {
  'name': name,
  'label': name,
  'type': type,
  'start': start,
  'unit': '',
  'options': ?options,
};

Map<String, Object?> formula(String name, String source) => {
  'name': name,
  'label': name,
  'formula': source,
  'unit': '',
};

Map<String, Object?> blueprint({
  String name = 'Test',
  List<Object?> values = const [],
  List<Object?> lists = const [],
  List<Object?> formulas = const [],
  List<Object?> screen = const [],
}) => {
  'name': name,
  'description': '',
  'icon': 'apps',
  'color': 'blue',
  'values': values,
  'lists': lists,
  'formulas': formulas,
  'screen': screen,
};

final Map<String, Object?> expenses = {
  'name': 'expenses',
  'label': '支出',
  'fields': [value('title', 'text'), value('amount', 'number')],
};

final Map<String, Object?> todos = {
  'name': 'todos',
  'label': 'やること',
  'fields': [value('title', 'text'), value('done', 'yesno')],
};

void main() {
  /// Runs what [blueprint] makes, which also has to pass validation.
  Future<(MiniAppRuntime, List<String>)> run(
    Map<String, Object?> blueprint,
  ) async {
    final compiled = compileBlueprint(blueprint);
    final manifest = await validateManifest(compiled.manifest);
    final workspace = Workspace(MemoryStore());
    final app = workspace.addApp(manifest);
    return (workspace.runtime(app.id), compiled.problems);
  }

  List<Map<String, Object?>> parts(MiniAppRuntime runtime, String component) =>
      [
        for (final part in runtime.app.components)
          if (part['component'] == component) part,
      ];
  String handler(MiniAppRuntime runtime, int button) =>
      ((parts(runtime, 'Button')[button]['action']! as Map)['event']
              as Map)['name']
          as String;

  test('a calculator works out its formulas in any order', () async {
    final (app, problems) = await run(
      blueprint(
        values: [
          value('people', 'number', start: '4'),
          value('total', 'number', start: '1000'),
        ],
        formulas: [
          formula('sentence', "'each ' + share"),
          formula('share', 'ceil(total / people)'),
        ],
        screen: [
          {'block': 'big', 'of': 'share'},
          {'block': 'text', 'text': '{share} x {people}'},
        ],
      ),
    );
    expect(problems, isEmpty);
    expect(app.state['share'], 250);
    expect(app.state['sentence'], 'each 250');
    // The input blocks nobody asked for are there all the same.
    expect(parts(app, 'TextField'), hasLength(2));
  });

  test('a record is added through the form, and the form is emptied', () async {
    final (app, problems) = await run(
      blueprint(
        lists: [expenses],
        formulas: [formula('sum', 'sum(expenses, amount)')],
      ),
    );
    expect(problems, isEmpty);
    app.handle('expenses__submit', {});
    expect(app.state['expenses'], isEmpty);

    app.data.set('/expenses__form/title', ' 本 ');
    app.data.set('/expenses__form/amount', '1200');
    app.handle('expenses__submit', {});
    final record = (app.state['expenses']! as List).single as Map;
    expect(record, containsPair('title', '本'));
    expect(record, containsPair('amount', 1200));
    expect(app.state['sum'], 1200);
    expect(app.state['expenses__form'], {'title': '', 'amount': ''});

    app.handle('expenses__delete', {'id': record['id']});
    expect(app.state['expenses'], isEmpty);
  });

  test('buttons set, add and clear', () async {
    final (app, problems) = await run(
      blueprint(
        values: [
          value('score', 'number', start: '1'),
          value('mood', 'choice', options: ['よい', 'わるい']),
        ],
        lists: [expenses],
        screen: [
          {
            'block': 'button',
            'label': '+1',
            'do': 'set',
            'to': 'score',
            'value': 'score + 1',
          },
          {
            'block': 'button',
            'label': '気分',
            'do': 'set',
            'to': 'mood',
            'value': 'わるい',
          },
          {
            'block': 'button',
            'label': '記録',
            'do': 'add',
            'to': 'expenses',
            'with': [
              {'field': 'title', 'value': 'コーヒー'},
              {'field': 'amount', 'value': 'score * 100'},
            ],
          },
          {'block': 'button', 'label': '消す', 'do': 'clear', 'to': 'expenses'},
        ],
      ),
    );
    expect(problems, isEmpty);
    app.handle(handler(app, 0), {});
    expect(app.state['score__shown'], 2);
    app.handle(handler(app, 1), {});
    expect(app.state['mood'], ['わるい']);
    app.handle(handler(app, 2), {});
    expect(
      (app.state['expenses']! as List).single,
      allOf(containsPair('title', 'コーヒー'), containsPair('amount', 200)),
    );
    app.handle(handler(app, 3), {});
    expect(app.state['expenses'], isEmpty);
  });

  test('a dice declared as a formula is rolled by its button', () async {
    final (app, problems) = await run(
      blueprint(
        formulas: [formula('dice', 'floor(random() * 6) + 1')],
        screen: [
          {'block': 'big', 'of': 'dice'},
          {
            'block': 'button',
            'label': '振る',
            'do': 'set',
            'to': 'dice',
            'value': 'dice',
          },
        ],
      ),
    );
    expect(problems, isEmpty);
    app.handle(handler(app, 0), {});
    expect(num.parse('${app.state['dice']}'), inInclusiveRange(1, 6));
  });

  test('a function that does not exist is not shown as text', () async {
    final (app, problems) = await run(
      blueprint(
        screen: [
          {
            'block': 'button',
            'label': '振る',
            'do': 'set',
            'to': 'dice',
            'value': 'Dice()',
          },
        ],
      ),
    );
    expect(problems.single, contains('no function Dice'));
    expect(parts(app, 'Button'), isEmpty);
  });

  test('a timer keeps a record of itself when it ends', () async {
    final (app, problems) = await run(
      blueprint(
        values: [value('minutes', 'number', start: '25')],
        lists: [
          {
            'name': 'sessions',
            'label': '記録',
            'fields': [value('what', 'text'), value('length', 'number')],
          },
        ],
        screen: [
          {'block': 'timer', 'of': 'minutes', 'to': 'sessions'},
        ],
      ),
    );
    expect(problems, isEmpty);
    expect(app.state['timer__clock'], '25:00');
    app.handle('timer__start_stop', {});
    expect(app.state['timer__running'], true);
    app.data.set('/timer__ends', 0);
    app.handle('timer__tick', {});
    expect(app.state['timer__running'], false);
    expect(app.state['timer__clock'], '25:00');
    expect(
      (app.state['sessions']! as List).single,
      allOf(containsPair('what', 'Test'), containsPair('length', 25)),
    );
    app.handle('timer__start_stop', {});
    app.handle('timer__reset', {});
    expect(app.state['timer__running'], false);
  });

  test('the newest record counts, also while there is none', () async {
    final (app, problems) = await run(
      blueprint(
        values: [value('goal', 'number', start: '60')],
        lists: [
          {
            'name': 'weights',
            'label': '体重',
            'fields': [value('weight', 'number')],
          },
        ],
        formulas: [formula('left', 'last(weights).weight - goal')],
      ),
    );
    expect(problems, isEmpty);
    expect(app.state['left'], isNotNull);
    for (final weight in ['70', '68.5']) {
      app.data.set('/weights__form/weight', weight);
      app.handle('weights__submit', {});
    }
    expect(app.state['left'], 8.5);
  });

  test('charts count per choice and add up per day', () async {
    final (app, problems) = await run(
      blueprint(
        lists: [
          {
            'name': 'logs',
            'label': '記録',
            'fields': [
              value('kind', 'choice', options: ['a', 'b']),
              value('minutes', 'number'),
            ],
          },
        ],
        screen: [
          {'block': 'chart', 'of': 'logs', 'by': 'kind', 'value': 'count'},
          {'block': 'chart', 'of': 'logs', 'by': 'date', 'value': 'minutes'},
        ],
      ),
    );
    expect(problems, isEmpty);
    for (final minutes in ['10', '20']) {
      app.data.set('/logs__form/minutes', minutes);
      app.handle('logs__submit', {});
    }
    final charts = [
      for (final chart in parts(app, 'BarChart'))
        app.state[((chart['data']! as Map)['@path'] as String).substring(1)]!
            as List,
    ];
    expect(charts[0], [
      {'label': 'a', 'value': 2},
    ]);
    expect(charts[1], hasLength(7));
    expect(charts[1].last, containsPair('value', 30));
  });

  test('what does not make sense is reported and left out', () async {
    final (app, problems) = await run(
      blueprint(
        formulas: [
          formula('bad', 'nothing + 1'),
          formula('circular', 'circular + 1'),
        ],
        screen: [
          {'block': 'big', 'of': 'rating'},
          {'block': 'text', 'text': 'これは {unknown} です'},
          {'block': 'list', 'of': 'missing'},
          {'block': 'text', 'text': '残る'},
        ],
      ),
    );
    expect(
      problems,
      containsAll([
        contains('"nothing" is not declared'),
        contains('formula circular'),
        contains('"rating"'),
        contains('{unknown}'),
        contains('"missing"'),
      ]),
    );
    expect(parts(app, 'Text').single['text'], '残る');
  });

  test('apps are linked without either knowing of the other', () async {
    final workspace = Workspace(MemoryStore());
    final shop = workspace.addApp(
      compileBlueprint(
        blueprint(
          name: '買い物',
          lists: [
            {
              'name': 'items',
              'label': '品物',
              'fields': [
                value('title', 'text'),
                value('amount', 'number'),
                value('done', 'yesno'),
              ],
            },
          ],
          screen: [
            {'block': 'button', 'label': '完了', 'do': 'finish', 'to': 'items'},
          ],
        ),
      ).manifest,
    );
    final money = workspace.addApp(
      compileBlueprint(blueprint(name: '家計簿', lists: [expenses])).manifest,
    );
    final ports = portsToConnect(shop, money)!;
    expect(ports.output.name, 'items_done');
    workspace.connect(
      fromApp: shop.id,
      output: ports.output.name,
      toApp: money.id,
      input: ports.input.name,
    );
    final runtime = workspace.runtime(shop.id);
    for (final (title, amount) in [('牛乳', '240'), ('パン', '180')]) {
      runtime.data.set('/items__form/title', title);
      runtime.data.set('/items__form/amount', amount);
      runtime.handle('items__submit', {});
    }
    runtime.data.set('/items/0/done', true);
    final done = parts(runtime, 'Button').indexWhere(
      (b) => handler(
        runtime,
        parts(runtime, 'Button').indexOf(b),
      ).startsWith('button_'),
    );
    runtime.handle(handler(runtime, done), {});
    expect(runtime.state['items'], hasLength(1));
    expect(
      (workspace.runtime(money.id).state['expenses']! as List).single,
      allOf(containsPair('title', '牛乳'), containsPair('amount', 240)),
    );
  });

  test('a list and a value with the same name do not clash', () async {
    final (_, problems) = await run(
      blueprint(values: [value('todos', 'number')], lists: [todos]),
    );
    expect(problems.single, contains('used twice'));
  });

  test('whatever a model writes, it does not break the compiler', () async {
    for (final junk in <Object?>[
      null,
      7,
      true,
      'x',
      <Object?>[],
      {'a': 1},
    ]) {
      for (final key in [
        'name',
        'icon',
        'values',
        'lists',
        'formulas',
        'screen',
      ]) {
        await run({...blueprint(), key: junk});
        await run({
          ...blueprint(),
          key: [junk],
        });
      }
      for (final block in [
        'big', 'text', 'progress', 'input', 'form', 'list', 'chart', 'timer', //
        'button',
      ]) {
        for (final action in ['set', 'add', 'finish', 'clear', junk]) {
          await run(
            blueprint(
              values: [value('n', 'number'), value('bad name', 'text')],
              lists: [todos],
              screen: [
                {
                  'block': block,
                  'of': junk,
                  'max': junk,
                  'text': junk,
                  'label': junk,
                  'do': action,
                  'to': junk,
                  'with': junk,
                  'value': junk,
                },
              ],
            ),
          );
        }
      }
    }
  });
}
