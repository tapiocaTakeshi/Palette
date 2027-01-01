import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';

import '../genui/palette_catalog.dart';
import '../model/mini_app.dart';
import 'expression.dart';
import 'mini_app_runtime.dart';

/// Icons and colours an app can choose from.
const List<String> appIcons = [
  'apps', 'cart', 'wallet', 'timer', 'chart', 'check', 'calendar', 'book', //
  'food', 'fitness', 'heart', 'travel', 'music', 'idea', 'home', 'work',
  'pet', 'game', 'weather', 'people', 'note', 'calculator', 'water', 'sleep',
];
const List<String> appColors = [
  'red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'pink', //
];

/// Checks that [manifest] is a mini app Palette can run, and returns it in
/// normal form.
///
/// A manifest comes from a model or from storage, so nothing about it is
/// assumed. Throws a [MiniAppFormatException] listing every problem found,
/// worded so that the model that wrote the manifest can correct it.
Future<Map<String, Object?>> validateManifest(Object? manifest) async {
  if (manifest is! Map<String, Object?>) {
    throw MiniAppFormatException(['アプリの定義はオブジェクトである必要があります']);
  }
  final check = _Check(manifest)..structure();
  check.throwIfAny();
  // The rest reads the manifest through MiniApp, which needs its structure
  // to be right.
  check.logic();
  check.throwIfAny();
  await check.surface();
  check.throwIfAny();
  return {
    for (final key in _keys)
      if (manifest[key] != null) key: manifest[key],
  };
}

const _keys = {
  'name', 'description', 'icon', 'color', 'components', 'data', //
  'computed', 'handlers', 'timers', 'outputs', 'inputs',
};

/// The keys of each step, by the one that names it. A `?` marks those that
/// may be left out.
const Map<String, List<String>> stepKeys = {
  'set': ['value'],
  'append': ['value'],
  'update': ['value', 'where?'],
  'remove': ['where'],
  'if': ['then', 'else?'],
  'each': ['do'],
  'run': [],
  'emit': ['value'],
  'open': [],
  'message': [],
};

class _Check {
  _Check(this.manifest);

  final Map<String, Object?> manifest;
  final List<String> problems = [];

  void throwIfAny() {
    if (problems.isNotEmpty) throw MiniAppFormatException(problems);
  }

  void structure() {
    final name = manifest['name'];
    if (name is! String || name.trim().isEmpty) {
      problems.add('name: アプリ名が必要です');
    }
    for (final key in ['description', 'icon', 'color']) {
      if (manifest[key] is! String?) problems.add('$key: 文字列にしてください');
    }
    final components = manifest['components'];
    if (components is! List ||
        components.isEmpty ||
        components.any((c) => c is! Map<String, Object?>)) {
      problems.add('components: A2UI コンポーネントのリストが必要です');
    }
    for (final key in ['data', 'computed', 'handlers']) {
      if (manifest[key] is! Map<String, Object?>?) {
        problems.add('$key: オブジェクトにしてください');
      }
    }
    for (final key in ['timers', 'outputs', 'inputs']) {
      final list = manifest[key];
      if (list is! List? ||
          (list?.any((e) => e is! Map<String, Object?>) ?? false)) {
        problems.add('$key: オブジェクトのリストにしてください');
      }
    }
    if (problems.isNotEmpty) return;

    for (final MapEntry(:key, :value) in _map('computed').entries) {
      if (value is! String) problems.add('computed.$key: 式の文字列にしてください');
    }
    for (final MapEntry(:key, :value) in _map('handlers').entries) {
      _steps('handlers.$key', value);
    }
    for (final (i, timer) in _list('timers').indexed) {
      final every = timer['every'];
      if (every is! num || every < 1) {
        problems.add('timers[$i].every: 1以上の秒数にしてください');
      }
      if (timer['run'] is! String) {
        problems.add('timers[$i].run: ハンドラ名が必要です');
      }
      if (timer['while'] is! String?) {
        problems.add('timers[$i].while: 式の文字列にしてください');
      }
    }
    for (final direction in ['outputs', 'inputs']) {
      final names = <Object?>{};
      for (final (i, port) in _list(direction).indexed) {
        final where = '$direction[$i]';
        final name = port['name'];
        if (name is! String || name.isEmpty) {
          problems.add('$where.name: 名前が必要です');
        } else if (!names.add(name)) {
          problems.add('$where.name: 「$name」が重複しています');
        }
        if (port['label'] is! String?) {
          problems.add('$where.label: 文字列にしてください');
        }
        _enum('$where.kind', port['kind'], PortKind.values);
        _enum('$where.type', port['type'], PortType.values);
        final fields = port['fields'];
        if (fields is! Map<String, Object?>?) {
          problems.add('$where.fields: オブジェクトにしてください');
        } else {
          fields?.forEach(
            (field, type) => _enum('$where.fields.$field', type, [
              PortType.text,
              PortType.number,
              PortType.boolean,
            ]),
          );
        }
        if (port['kind'] == 'value' && port['path'] is! String) {
          problems.add('$where.path: kind が value のポートには path が必要です');
        }
        if (direction == 'inputs' &&
            port['kind'] == 'event' &&
            port['handler'] is! String) {
          problems.add('$where.handler: kind が event の入力には handler が必要です');
        }
      }
    }
  }

  void _enum(String where, Object? value, List<Enum> allowed) {
    if (!allowed.any((e) => e.name == value)) {
      problems.add(
        '$where: ${allowed.map((e) => e.name).join(' / ')} のどれかにしてください',
      );
    }
  }

  void _steps(String where, Object? steps) {
    if (steps is! List) {
      problems.add('$where: ステップのリストにしてください');
      return;
    }
    for (final (i, step) in steps.indexed) {
      final at = '$where[$i]';
      if (step is! Map<String, Object?>) {
        problems.add('$at: オブジェクトにしてください');
        continue;
      }
      final kinds = stepKeys.keys.where(step.containsKey).toList();
      if (kinds.length != 1) {
        problems.add('$at: ${stepKeys.keys.join(' / ')} のどれか1つを指定してください');
        continue;
      }
      final kind = kinds.single;
      if (step[kind] is! String) problems.add('$at.$kind: 文字列にしてください');
      final keys = stepKeys[kind]!;
      for (final key in keys) {
        final name = key.replaceAll('?', '');
        final value = step[name];
        if (value == null) {
          if (name == key) problems.add('$at.$name: 必要です');
        } else if (const {'then', 'else', 'do'}.contains(name)) {
          _steps('$at.$name', value);
        } else if (value is! String) {
          problems.add('$at.$name: 式の文字列にしてください (文字列なら "\'...\'")');
        }
      }
      for (final key in step.keys) {
        if (key != kind && !keys.contains(key) && !keys.contains('$key?')) {
          problems.add('$at: $kind に「$key」は指定できません');
        }
      }
    }
  }

  Map<String, Object?> _map(String key) =>
      manifest[key] as Map<String, Object?>? ?? const {};

  List<Map<String, Object?>> _list(String key) =>
      (manifest[key] as List? ?? const []).cast();

  void logic() {
    final app = MiniApp(id: 'check', manifest: manifest);

    for (final key in ['icon', 'color']) {
      final allowed = key == 'icon' ? appIcons : appColors;
      if (manifest[key] != null && !allowed.contains(manifest[key])) {
        problems.add('$key: ${allowed.join(', ')} のどれかにしてください');
      }
    }

    for (final MapEntry(key: path, value: source) in app.computed.entries) {
      _writablePath('computed.$path', path);
      _expression('computed.$path', source);
    }
    if (problems.isEmpty) _computedValues(app);

    for (final MapEntry(:key, value: steps) in app.handlers.entries) {
      _stepLogic('handlers.$key', steps, app);
    }
    for (final (i, timer) in app.timers.indexed) {
      _handler('timers[$i].run', timer.handler, app);
      _expression('timers[$i].while', timer.condition);
    }
    for (final (list, ports) in [
      ('outputs', app.outputs),
      ('inputs', app.inputs),
    ]) {
      for (final port in ports) {
        final where = '$list.${port.name}';
        if (port.path case final path?) _boundPath(where, path, app);
        if (list == 'inputs' && port.path != null) {
          if (app.computed.containsKey(port.path)) {
            problems.add('$where: 計算で決まる ${port.path} には入力できません');
          }
        }
        if (port.handler case final handler?) _handler(where, handler, app);
      }
    }
    _components(app);
  }

  /// Evaluates the computed values once, on the initial data, so that the
  /// bindings to them are known.
  void _computedValues(MiniApp app) {
    final model = DataModel(app.data);
    for (final MapEntry(key: path, value: source) in app.computed.entries) {
      try {
        final scope = ExpressionScope(state: model.get('/'), event: null);
        model.set(path, Expression.parse(source).evaluate(scope));
      } on ExpressionException {
        // It may need data the user has not entered yet.
      } on A2uiError catch (error) {
        problems.add('computed.$path: ${error.message}');
      }
    }
    model.dispose();
  }

  void _expression(String where, String source) {
    try {
      Expression.parse(source);
    } on ExpressionException catch (error) {
      problems.add('$where: $error');
    }
  }

  void _writablePath(String where, String path) {
    if (!path.startsWith('/') || path == '/') {
      problems.add('$where: パスは /items のように / から始めてください');
    }
  }

  void _handler(String where, String name, MiniApp app) {
    if (!app.handlers.containsKey(name)) {
      problems.add('$where: 「$name」というハンドラが handlers にありません');
    }
  }

  /// Checks that the first part of [path] exists, so a misspelt path is
  /// reported instead of showing nothing.
  void _boundPath(String where, String path, MiniApp app) {
    if (!path.startsWith('/') || path == '/') return;
    final top = path.split('/')[1];
    final known =
        app.data.containsKey(top) ||
        app.computed.keys.any((p) => p == '/$top' || p.startsWith('/$top/'));
    if (!known) problems.add('$where: data にも computed にも /$top がありません');
  }

  void _stepLogic(String where, List<Object?> steps, MiniApp app) {
    for (final (i, Map<String, Object?> step)
        in steps.cast<Map<String, Object?>>().indexed) {
      final at = '$where[$i]';
      final kind = stepKeys.keys.firstWhere(step.containsKey);
      final target = step[kind]! as String;
      switch (kind) {
        case 'set' || 'append' || 'update' || 'remove':
          _writablePath('$at.$kind', target);
          _boundPath('$at.$kind', target, app);
          if (app.computed.containsKey(target)) {
            problems.add('$at.$kind: $target は computed なので書き換えられません');
          }
        case 'run':
          _handler('$at.run', target, app);
        case 'emit':
          final port = app.output(target);
          if (port?.kind != PortKind.event) {
            problems.add('$at.emit: 「$target」という event の出力が outputs にありません');
          }
        case 'open':
          if (app.output(target) == null) {
            problems.add('$at.open: 「$target」という出力が outputs にありません');
          }
        default:
          _expression('$at.$kind', target);
      }
      for (final key in ['value', 'where']) {
        if (step[key] case final String source) _expression('$at.$key', source);
      }
      for (final key in ['then', 'else', 'do']) {
        if (step[key] case final List<Object?> inner) {
          _stepLogic('$at.$key', inner, app);
        }
      }
    }
  }

  /// Checks what the components refer to outside the component tree.
  void _components(MiniApp app) {
    for (final component in app.components) {
      final where = 'components.${component['id']}';
      void visit(Object? value) {
        if (value is List) value.forEach(visit);
        if (value is! Map<String, Object?>) return;
        if (value['event'] case {'name': final String name}) {
          _handler(where, name, app);
        }
        if (value['@path'] case final String path) _boundPath(where, path, app);
        if (value case {'componentId': _, 'path': final String path}) {
          _boundPath(where, path, app);
        }
        if (value['@call'] case final String name
            when !name.startsWith('@') &&
                !paletteCatalog.functions.containsKey(name)) {
          problems.add('$where: 「$name」という関数はカタログにありません');
        }
        value.values.forEach(visit);
      }

      visit(component);
    }
  }

  /// Renders the components without widgets, which reports what the A2UI
  /// renderer would reject.
  Future<void> surface() async {
    final app = MiniApp(id: 'check', manifest: manifest);
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [paletteCatalog],
      validationConfig: const ValidationConfig(allowOrphanComponents: true),
    );
    try {
      SurfaceModel<ComponentImplementation>? surface;
      processor.model.onSurfaceCreated.subscribe((s) => surface = s);
      processor.processMessages([
        createSurfaceMessage(manifest, data: app.data),
      ]);
      final resolver = NodeResolver(surface!);
      resolver.rootNode.peek();
      resolver.dispose();
    } on A2uiError catch (error) {
      problems.add('components: ${error.message}');
    } finally {
      processor.dispose();
    }
  }
}
