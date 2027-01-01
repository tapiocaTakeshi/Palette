import 'dart:math' as math;

import '../model/app_link.dart';
import '../model/looks.dart';
import '../model/mini_app.dart';
import '../runtime/expression.dart';
import 'formula.dart';

/// What became of a blueprint.
typedef CompiledBlueprint = ({
  /// The mini app, in the form `validateManifest` takes.
  Map<String, Object?> manifest,

  /// What did not make sense and was left out, worded for the model.
  List<String> problems,
});

/// Builds a mini app from a blueprint.
///
/// A small model decides what the app holds, calculates and shows. Everything
/// that has to be exact is made here: the A2UI components, the handlers, and
/// the ports through which apps are linked, which every app gets.
CompiledBlueprint compileBlueprint(Map<String, Object?> blueprint) =>
    _Compiler(blueprint).compile();

/// The ports to connect when the user asked to link [app] to [other], or null
/// if nothing fits. What happened goes before what merely is, and a link that
/// fills more fields before one that fills fewer.
({Port output, Port input})? portsToConnect(MiniApp app, MiniApp other) {
  ({Port output, Port input})? best;
  var bestScore = 0;
  for (final output in app.outputs) {
    for (final input in other.inputs) {
      if (!canLink(output, input)) continue;
      // A value overwrites what the user typed, so it needs the same label.
      if (input.kind == PortKind.value && output.label != input.label) continue;
      final score =
          10 * (suggestMapping(output, input)?.length ?? 0) +
          (output.name.endsWith('_done') ? 5 : 0) +
          1;
      if (score > bestScore) {
        best = (output: output, input: input);
        bestScore = score;
      }
    }
  }
  return best;
}

enum _Type { number, text, yesno, date, choice }

class _Field {
  _Field(this.name, this.label, this.type, this.unit, this.options);

  final String name;
  final String label;
  final _Type type;
  final String unit;
  final List<String> options;

  PortType get portType =>
      type == _Type.number ? PortType.number : PortType.text;

  /// The expression for a field nobody filled in.
  String get blank => switch (type) {
    _Type.number => '0',
    _Type.text => "''",
    _Type.yesno => 'false',
    _Type.date => 'today()',
    _Type.choice => _quote(options.first),
  };

  /// [source] brought to this field's type.
  String convert(String source) => switch (type) {
    _Type.number => 'number($source)',
    _Type.yesno => '!!($source)',
    _ => 'text($source)',
  };
}

class _List {
  _List(this.name, this.label, this.fields);

  final String name;
  final String label;
  final List<_Field> fields;

  Iterable<_Field> ofType(_Type type) => fields.where((f) => f.type == type);
  _Field? field(String name) => fields.where((f) => f.name == name).firstOrNull;

  _Field? get check => ofType(_Type.yesno).firstOrNull;

  /// The fields the user fills in and other apps can send.
  List<_Field> get entered => [
    for (final field in fields)
      if (field.type != _Type.yesno) field,
  ];

  /// What a record goes by.
  _Field get title =>
      ofType(_Type.text).firstOrNull ?? entered.firstOrNull ?? fields.first;
}

class _Formula {
  _Formula(this.name, this.label, this.source, this.unit);

  final String name;
  final String label;
  final String source;
  final String unit;
  bool isNumber = true;
}

String _quote(String text) =>
    "'${text.replaceAll(r'\', '').replaceAll("'", '’')}'";

class _Compiler {
  _Compiler(this._blueprint);

  final Map<String, Object?> _blueprint;
  final List<String> _problems = [];

  final Map<String, _Field> _values = {};
  final Map<String, String> _starts = {};

  /// The formulas of the values that were declared as formulas.
  final Map<String, String> _rolled = {};
  final Map<String, _List> _lists = {};
  final Map<String, _Formula> _formulas = {};

  final List<Map<String, Object?>> _components = [];
  final Map<String, Object?> _data = {};
  final Map<String, String> _computed = {};
  final Map<String, Object?> _handlers = {};
  final List<Object?> _timers = [];
  final List<Map<String, Object?>> _outputs = [];
  final List<Map<String, Object?>> _inputs = [];

  late final FormulaNames _names = FormulaNames(
    values: {
      for (final value in _values.values)
        value.name: switch (value.type) {
          _Type.number => 'number(state.${value.name})',
          _Type.choice => 'first(state.${value.name})',
          _ => 'state.${value.name}',
        },
      for (final formula in _formulas.values)
        formula.name: 'state.${formula.name}',
    },
    lists: {
      for (final list in _lists.values)
        list.name: {'date', for (final field in list.fields) field.name},
    },
  );

  CompiledBlueprint compile() {
    _declare();
    _addValues();
    _addLists();
    _addFormulas();
    final screen = _screen();
    _addPorts();
    _components.insert(0, {
      'id': 'root',
      'component': 'Column',
      'children': screen,
    });
    final icon = _blueprint['icon'];
    final color = _blueprint['color'];
    return (
      manifest: {
        'name': _text(_blueprint, 'name', 'ミニアプリ'),
        'description': _text(_blueprint, 'description', ''),
        'icon': appIcons.contains(icon) ? icon : appIcons.first,
        'color': appColors.contains(color) ? color : appColors.first,
        'components': _components,
        'data': _data,
        'computed': _computed,
        'handlers': _handlers,
        'timers': _timers,
        'outputs': _outputs,
        'inputs': _inputs,
        'blueprint': _blueprint,
      },
      problems: _problems,
    );
  }

  // --- What the app holds --------------------------------------------------

  static List<Map<String, Object?>> _records(Object? json) => [
    if (json is List)
      for (final item in json)
        if (item is Map<String, Object?>) item,
  ];

  static String _text(Map<String, Object?> json, String key, String fallback) {
    final text = switch (json[key]) {
      final String text => text.trim(),
      final Object value when value is num || value is bool => '$value',
      _ => '',
    };
    return text.isEmpty ? fallback : text;
  }

  _Field _field(Map<String, Object?> json) {
    final name = _text(json, 'name', 'field');
    final options = <String>{
      if (json['options'] case final List<Object?> options)
        for (final option in options)
          if (displayText(option).trim() case final text when text.isNotEmpty)
            text,
    }.toList();
    var type =
        _Type.values.where((t) => t.name == json['type']).firstOrNull ??
        _Type.text;
    // A choice without a choice is something to type in.
    if (type == _Type.choice && options.length < 2) type = _Type.text;
    return _Field(
      name,
      _text(json, 'label', name),
      type,
      _text(json, 'unit', ''),
      options,
    );
  }

  static final _validName = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');

  void _declare() {
    final taken = <String>{};
    bool take(String name) {
      if (!_validName.hasMatch(name)) {
        _problems.add(
          '"$name" cannot be a name. Use lower case letters, digits and _.',
        );
        return false;
      }
      if (taken.add(name)) return true;
      _problems.add('"$name" is used twice. Give each its own name.');
      return false;
    }

    final screen = _records(_blueprint['screen']);
    for (final json in _records(_blueprint['lists'])) {
      final name = _text(json, 'name', 'list');
      final fields = <String, _Field>{};
      for (final field in _records(json['fields']).map(_field)) {
        // Every record has the day it was added anyway.
        if (field.name == 'date' || field.name == 'id') continue;
        if (!_validName.hasMatch(field.name)) {
          _problems.add(
            '"${field.name}" cannot be a name. Use lower case letters, digits '
            'and _.',
          );
          continue;
        }
        fields.putIfAbsent(field.name, () => field);
      }
      // A record needs something to go by.
      if (fields.values.every((f) => f.type == _Type.yesno)) {
        fields['item'] = _Field('item', '内容', _Type.text, '', const []);
      }
      if (take(name)) {
        _lists[name] = _List(
          name,
          _text(json, 'label', name),
          fields.values.toList(),
        );
      }
    }
    for (final json in _records(_blueprint['values'])) {
      final value = _field(json);
      if (take(value.name)) {
        _values[value.name] = value;
        _starts[value.name] = _text(json, 'start', '');
      }
    }
    for (final json in _records(_blueprint['formulas'])) {
      final name = _text(json, 'name', 'result');
      if (take(name)) {
        _formulas[name] = _Formula(
          name,
          _text(json, 'label', name),
          _text(json, 'formula', ''),
          _text(json, 'unit', ''),
        );
      }
    }

    // A formula that a button sets is really a value, such as a dice roll.
    for (final block in screen) {
      if (block case {'block': 'button', 'do': 'set', 'to': final String to}) {
        final formula = _formulas.remove(to);
        if (formula == null) continue;
        _rolled[to] = formula.source;
        _values[to] = _Field(
          to,
          formula.label,
          _Type.text,
          formula.unit,
          const [],
        );
        _starts[to] = '';
      }
    }

    // What a button sets or a timer counts is a value, declared or not.
    for (final block in screen) {
      final (name, label, start) = switch (block) {
        {'block': 'button', 'do': 'set', 'to': final String name} => (
          name,
          '結果',
          '',
        ),
        {'block': 'timer', 'of': final String name} => (name, '時間', '25'),
        _ => ('', '', ''),
      };
      if (name.isEmpty || taken.contains(name) || !take(name)) continue;
      final timer = block['block'] == 'timer';
      _values[name] = _Field(
        name,
        label,
        timer ? _Type.number : _Type.text,
        timer ? '分' : '',
        const [],
      );
      _starts[name] = start;
    }

    // Whatever the user is asked for has to be kept somewhere.
    for (final block in screen) {
      if (block case {'block': 'input', 'of': final String name}) {
        if (taken.contains(name) || !take(name)) continue;
        _problems.add('input: "$name" is not in values. Declare it there.');
        _values[name] = _Field(name, name, _Type.number, '', const []);
        _starts[name] = '';
      }
    }
  }

  void _addValues() {
    for (final value in _values.values) {
      final start = _starts[value.name]!;
      _data[value.name] = switch (value.type) {
        _Type.yesno => const {'true', 'yes', 'はい', '1'}.contains(start),
        _Type.choice => [
          value.options.contains(start) ? start : value.options.first,
        ],
        // A date that is not written as one cannot be shown.
        _Type.date => DateTime.tryParse(start) == null ? '' : start,
        // What is typed in is text.
        _ => start,
      };
      switch (value.type) {
        case _Type.number:
          _computed['/${value.name}__shown'] = 'number(state.${value.name})';
        case _Type.choice:
          _computed['/${value.name}__shown'] = 'first(state.${value.name})';
        case _Type.yesno:
          _computed['/${value.name}__shown'] =
              "state.${value.name} ? 'はい' : 'いいえ'";
        case _Type.text || _Type.date:
      }
    }
  }

  Map<String, Object?> _blankForm(_List list) => {
    for (final field in list.entered)
      field.name: field.type == _Type.choice ? [field.options.first] : '',
  };

  void _addLists() {
    for (final list in _lists.values) {
      final name = list.name;
      _data[name] = <Object?>[];
      _data['${name}__form'] = _blankForm(list);
      if (list.check == null) {
        _computed['/${name}__newest'] = 'slice(reverse(state.$name), 0, 50)';
      }
      _computed['/${name}__empty'] = "len(state.$name) == 0 ? 'まだありません' : ''";

      final required = list.title;
      String form(_Field field) {
        final source = 'state.${name}__form.${field.name}';
        return switch (field.type) {
          _Type.choice => 'first($source)',
          _Type.date => '$source || today()',
          _Type.text => 'trim($source)',
          _ => source,
        };
      }

      _handlers['${name}__submit'] = [
        {
          'if': required.type == _Type.text || required.type == _Type.number
              ? "trim(state.${name}__form.${required.name}) == ''"
              : 'false',
          'then': [
            {'message': _quote('${required.label}を入力してください')},
          ],
          'else': [
            ..._add(list, {for (final f in list.entered) f.name: form(f)}),
            {'set': '/${name}__form', 'value': _literal(_blankForm(list))},
          ],
        },
      ];
      _handlers['${name}__receive'] = [
        _append(list, {
          for (final field in list.entered)
            field.name: 'event[${_quote(_portNames(list)[field]!)}]',
        }),
      ];
      _handlers['${name}__delete'] = [
        {'remove': '/$name', 'where': 'it.id == event.id'},
      ];
    }
  }

  static String _literal(Object? value) => switch (value) {
    final Map<String, Object?> map =>
      '{${[for (final e in map.entries) '${e.key}: ${_literal(e.value)}'].join(', ')}}',
    final List<Object?> list => '[${list.map(_literal).join(', ')}]',
    final String text => _quote(text),
    _ => '$value',
  };

  Map<String, Object?> _append(_List list, Map<String, String> sources) => {
    'append': '/${list.name}',
    'value':
        '{id: id(), date: today(), ${[for (final field in list.fields)
          if (sources[field.name] case final source?) '${field.name}: ($source) == null ? ${field.blank} : ${field.convert(source)}' else '${field.name}: ${field.blank}'].join(', ')}}',
  };

  /// Adds a record and tells linked apps. A record that came from a linked
  /// app is not passed on, so that two apps can be linked both ways.
  List<Map<String, Object?>> _add(_List list, Map<String, String> sources) => [
    _append(list, sources),
    {
      'emit': '${list.name}_added',
      'value': _portRecord(list, 'last(state.${list.name})'),
    },
  ];

  // --- Formulas ------------------------------------------------------------

  void _addFormulas() {
    final waiting = {
      for (final formula in _formulas.values) formula.name: formula,
    };
    final translated = <String, Formula>{};
    for (final formula in _formulas.values) {
      try {
        final result = _names.translate(formula.source);
        Expression.parse(result.source);
        translated[formula.name] = result;
      } on FormulaException catch (error) {
        _problems.add('formula ${formula.name}: $error');
      } on ExpressionException catch (error) {
        _problems.add('formula ${formula.name}: $error');
      }
    }
    // In the order they depend on each other.
    while (true) {
      final ready = [
        for (final name in waiting.keys)
          if (translated[name] case final formula?
              when formula.uses.every((used) => !waiting.containsKey(used)))
            name,
      ];
      if (ready.isEmpty) break;
      for (final name in ready) {
        final formula = waiting.remove(name)!;
        formula.isNumber = _isNumber(translated[name]!.source);
        _computed['/$name'] = formula.isNumber
            ? 'round(${translated[name]!.source}, 2)'
            : 'text(${translated[name]!.source})';
      }
    }
    for (final name in waiting.keys) {
      _formulas.remove(name);
      if (translated.containsKey(name)) {
        _problems.add(
          'formula $name: it depends on itself or on a formula '
          'that is wrong.',
        );
      }
    }
  }

  /// Whether [source] gives a number, found by working it out on an app in
  /// which every list holds one record.
  bool _isNumber(String source) {
    final state = <String, Object?>{
      ..._data,
      for (final list in _lists.values)
        list.name: [
          {
            'id': '1',
            'date': '2026-01-31',
            for (final field in list.fields)
              field.name: switch (field.type) {
                _Type.number => 1,
                _Type.yesno => false,
                _Type.choice => field.options.first,
                _Type.date => '2026-01-31',
                _Type.text => 'a',
              },
          },
        ],
    };
    Object? run(String source) {
      try {
        return Expression.parse(source)
            .evaluate(ExpressionScope(state: state, event: null));
      } on ExpressionException {
        return 0;
      }
    }

    for (final MapEntry(key: path, value: source) in _computed.entries) {
      state[path.substring(1)] = run(source);
    }
    return run(source) is num;
  }

  /// Where [name] can be shown from, or null if there is no such thing.
  ({String path, String label, bool isNumber, String unit})? _shown(
    Object? name,
  ) {
    if (_formulas[name] case final formula?) {
      return (
        path: '/$name',
        label: formula.label,
        isNumber: formula.isNumber,
        unit: formula.unit,
      );
    }
    if (_values[name] case final value?) {
      final path = '/$name';
      return (
        path: _computed.containsKey('${path}__shown') ? '${path}__shown' : path,
        label: value.label,
        isNumber: value.type == _Type.number,
        unit: value.unit,
      );
    }
    if (_lists[name] case final list?) {
      _computed.putIfAbsent('/${name}__count', () => 'len(state.$name)');
      return (
        path: '/${name}__count',
        label: list.label,
        isNumber: true,
        unit: '件',
      );
    }
    return null;
  }

  // --- The screen ----------------------------------------------------------

  /// Adds a component and returns its id.
  String _part(String component, Map<String, Object?> properties) {
    final id = 'c${_components.length}';
    _components.add({'id': id, 'component': component, ...properties});
    return id;
  }

  String _column(List<String> children) =>
      _part('Column', {'children': children});

  static Map<String, Object?> _format(String text) => {
    '@call': 'formatString',
    'args': {'value': text},
  };

  static String _slot(String path, {required bool isNumber}) =>
      isNumber ? '\${formatNumber(value: \${$path})}' : '\${$path}';

  /// [text] with what stands in braces in it replaced.
  Object? _sentence(String text) {
    if (!text.contains('{')) return text;
    var failed = false;
    final result = text.replaceAll(r'$', '').replaceAllMapped(
      RegExp(r'\{([^{}]*)\}'),
      (match) {
        final source = match[1]!.trim();
        if (_shown(source) case final shown?) {
          return _slot(shown.path, isNumber: shown.isNumber);
        }
        try {
          final formula = _names.translate(source).source;
          Expression.parse(formula);
          final isNumber = _isNumber(formula);
          final path = '/text__${_computed.length}';
          _computed[path] = formula;
          return _slot(path, isNumber: isNumber);
        } on Exception {
          failed = true;
          _problems.add('text: {$source} is not a value or a formula.');
          return '';
        }
      },
    );
    return failed ? null : _format(result);
  }

  List<String> _screen() {
    final blocks = _records(_blueprint['screen']);
    _complete(blocks);
    final children = <String>[];

    for (var i = 0; i < blocks.length;) {
      bool isResult(Map<String, Object?> block) =>
          const {'big', 'text', 'progress'}.contains(block['block']);
      if (isResult(blocks[i])) {
        // Results that follow each other belong together.
        final group = <String>[];
        var hasBig = false;
        for (; i < blocks.length && isResult(blocks[i]); i++) {
          final parts = _result(blocks[i], first: !hasBig);
          hasBig |= blocks[i]['block'] == 'big' && parts.isNotEmpty;
          group.addAll(parts);
        }
        if (group.isEmpty) continue;
        final column = _column(group);
        children.add(hasBig ? _part('Card', {'child': column}) : column);
      } else if (blocks[i]['block'] == 'button') {
        final buttons = <({String id, int length})>[];
        for (; i < blocks.length && blocks[i]['block'] == 'button'; i++) {
          final id = _button(blocks[i], primary: buttons.isEmpty);
          final label = _text(blocks[i], 'label', '');
          if (id != null) buttons.add((id: id, length: label.length));
        }
        children.addAll(_buttonRows(buttons));
      } else {
        final block = blocks[i++];
        children.addAll(switch (block['block']) {
          'input' => _input(block),
          'form' => _form(block),
          'list' => _list(block),
          'chart' => _chart(block),
          'timer' => _timer(block),
          _ => const [],
        });
      }
    }
    return children;
  }

  /// Adds the blocks without which something could not be used.
  void _complete(List<Map<String, Object?>> blocks) {
    bool has(Object? block, String name, [String key = 'of']) =>
        blocks.any((b) => b['block'] == block && b[key] == name);
    final set = {
      for (final block in blocks)
        if (block case {'block': 'button', 'do': 'set', 'to': final String to})
          to,
    };
    // What a button changes has to be seen.
    final unseen = [
      for (final name in set)
        if (_values.containsKey(name) &&
            !blocks.any((b) => b['block'] != 'button' && '$b'.contains(name)) &&
            !_formulas.values.any((f) => f.source.contains(name)))
          name,
    ];
    blocks.insertAll(0, [
      for (final name in unseen) {'block': 'big', 'of': name},
    ]);
    final asked = [
      for (final name in _values.keys)
        if (!has('input', name) && !set.contains(name)) name,
    ];
    for (final name in _lists.keys) {
      if (!has('list', name)) blocks.add({'block': 'list', 'of': name});
      if (!has('form', name) && !has('timer', name, 'to')) {
        // A button adds the same thing every time, which does for a glass of
        // water but not for anything that has a name.
        final adds =
            _lists[name]!.ofType(_Type.text).isEmpty &&
            blocks.any(
              (b) =>
                  b['block'] == 'button' && b['do'] == 'add' && b['to'] == name,
            );
        if (!adds) {
          blocks.insert(
            blocks.indexWhere((b) => b['block'] == 'list' && b['of'] == name),
            {'block': 'form', 'of': name},
          );
        }
      }
    }
    for (final name in asked) {
      blocks.add({'block': 'input', 'of': name});
    }
    final seen = <String>{};
    blocks.removeWhere((block) => !seen.add('$block'));
  }

  List<String> _result(Map<String, Object?> block, {required bool first}) {
    switch (block['block']) {
      case 'text':
        final sentence = _sentence(_text(block, 'text', ''));
        return [
          if (sentence != null && sentence != '')
            _part('Text', {'text': sentence}),
        ];
      case 'progress':
        final value = _shown(block['of']);
        final max = _shown(block['max']);
        if (value == null || max == null || !value.isNumber || !max.isNumber) {
          _unknown('progress', value == null ? block['of'] : block['max']);
          return const [];
        }
        return [
          _part('ProgressBar', {
            'value': {'@path': value.path},
            'max': {'@path': max.path},
            'label': _format(
              '${_slot(value.path, isNumber: true)} / '
              '${_slot(max.path, isNumber: true)}${max.unit}',
            ),
          }),
        ];
      default:
        final shown = _shown(block['of']);
        if (shown == null) {
          _unknown('big', block['of']);
          return const [];
        }
        return [
          _part('Text', {'text': shown.label, 'variant': 'caption'}),
          _part('Text', {
            'text': _format(
              '${first ? '#' : '##'} '
              '${_slot(shown.path, isNumber: shown.isNumber)}${shown.unit}',
            ),
          }),
        ];
    }
  }

  void _unknown(String block, Object? name) => _problems.add(
    '$block: "$name" is not declared. Add it to values or formulas, or use '
    'one of: ${[..._values.keys, ..._formulas.keys].join(', ')}.',
  );

  /// The component that edits [field] at [path].
  String _editor(_Field field, String path, [int? weight]) {
    final label = field.unit.isEmpty
        ? field.label
        : '${field.label}（${field.unit}）';
    final binding = {
      'label': label,
      'value': {'@path': path},
      'weight': ?weight,
    };
    return switch (field.type) {
      _Type.number => _part('TextField', {...binding, 'variant': 'number'}),
      _Type.text => _part('TextField', binding),
      _Type.yesno => _part('CheckBox', binding),
      _Type.date => _part('DateTimeInput', {...binding, 'enableDate': true}),
      _Type.choice => _part('ChoicePicker', {
        ...binding,
        'options': [
          for (final option in field.options)
            {'label': option, 'value': option},
        ],
        'displayStyle': 'chips',
      }),
    };
  }

  List<String> _input(Map<String, Object?> block) {
    final value = _values[block['of']];
    if (value != null) return [_editor(value, '/${value.name}')];
    if (!_formulas.containsKey(block['of'])) {
      _problems.add(
        'input: "${block['of']}" is not in values. Declare it there.',
      );
    }
    return const [];
  }

  _List? _listOf(String block, Object? name) {
    final list = _lists[name];
    if (list == null) {
      _problems.add('$block: there is no list "$name". Declare it in lists.');
    }
    return list;
  }

  String _iconButton(String icon, String label, Map<String, Object?> event) =>
      _part('Button', {
        'child': _part('Icon', {'name': icon}),
        'variant': 'borderless',
        'accessibility': {'label': label},
        'action': {'event': event},
      });

  List<String> _form(Map<String, Object?> block) {
    final list = _listOf('form', block['of']);
    if (list == null) return const [];
    final path = '/${list.name}__form';
    final submit = {'name': '${list.name}__submit'};
    final fields = list.entered;
    final short =
        fields.length <= 2 &&
        fields.every((f) => f.type == _Type.number || f.type == _Type.text);
    if (short) {
      return [
        _part('Row', {
          'align': 'center',
          'children': [
            for (final field in fields)
              _editor(field, '$path/${field.name}', 1),
            _iconButton('add', '追加', submit),
          ],
        }),
      ];
    }
    return [
      for (final field in fields) _editor(field, '$path/${field.name}'),
      _part('Button', {
        'child': _part('Text', {'text': '追加'}),
        'variant': 'primary',
        'action': {'event': submit},
      }),
    ];
  }

  List<String> _list(Map<String, Object?> block) {
    final list = _listOf('list', block['of']);
    if (list == null) return const [];
    final check = list.check;
    final title = list.title;
    final right = list
        .ofType(_Type.number)
        .where((f) => f != title)
        .firstOrNull;
    String slot(_Field field) =>
        '${_slot(field.name, isNumber: field.type == _Type.number)}'
        '${field.unit}';
    final details = [
      if (check == null) r'${date}',
      for (final field in list.entered)
        if (field != title && field != right) slot(field),
    ];
    final row = _part('Row', {
      'align': 'center',
      'children': [
        if (check != null)
          _part('CheckBox', {
            'label': details.isEmpty && title.type == _Type.text
                ? {'@path': title.name}
                : _format([slot(title), ...details].join('　')),
            'value': {'@path': check.name},
            'weight': 1,
          })
        else
          _part('Column', {
            'weight': 1,
            'children': [
              _part('Text', {'text': _format(slot(title))}),
              _part('Text', {
                'text': _format(details.join('　')),
                'variant': 'caption',
              }),
            ],
          }),
        if (right != null) _part('Text', {'text': _format(slot(right))}),
        _iconButton('delete', '削除', {
          'name': '${list.name}__delete',
          'context': {
            'id': {'@path': 'id'},
          },
        }),
      ],
    });
    return [
      _part('Text', {'text': '### ${list.label}'}),
      // A checkbox writes to the record it is in, so a list with one shows
      // the records themselves and not a copy in another order.
      _part('Column', {
        'children': {
          'componentId': row,
          'path': check == null ? '/${list.name}__newest' : '/${list.name}',
        },
      }),
      _part('Text', {
        'text': {'@path': '/${list.name}__empty'},
        'variant': 'caption',
      }),
    ];
  }

  List<String> _chart(Map<String, Object?> block) {
    final list = _listOf('chart', block['of']);
    if (list == null) return const [];
    final by = list.field('${block['by']}');
    final measured = list.field('${block['value']}');
    final value = measured?.type == _Type.number ? measured : null;
    final amount = value == null ? '1' : 'it.${value.name}';
    final path = '/${list.name}__chart_${_components.length}';
    final byDay = by == null || by.type == _Type.date;
    _computed[path] = byDay
        ? "map(map(range(7), addDays(today(), it - 6)), {label: replace(slice(it, 5), '-', '/'), "
              'value: sum(filter(state.${list.name}, it.${by?.name ?? 'date'} == parent), $amount)})'
        : 'map(group(state.${list.name}, it.${by.name}, $amount), '
              '{label: text(it.key), value: it.sum})';
    final measure = value?.label ?? '件数';
    return [
      _part('BarChart', {
        'title': byDay ? 'この7日間の$measure' : '${by.label}ごとの$measure',
        'data': {'@path': path},
        'unit': value == null ? '件' : value.unit,
      }),
    ];
  }

  // --- Buttons -------------------------------------------------------------

  String? _button(Map<String, Object?> block, {required bool primary}) {
    final label = _text(block, 'label', '実行');
    final to = block['to'];
    final list = _lists[to];
    final List<Map<String, Object?>> steps;
    switch (block['do']) {
      case 'set':
        final value = _values[to];
        // A formula brings itself up to date.
        if (value == null) return null;
        final given = displayText(block['value']).trim();
        final source = _translated(
          'button "$label"',
          given == to ? _rolled[to] ?? given : given,
          value,
        );
        if (source == null) return null;
        steps = [
          {
            'set': '/$to',
            'value': switch (value.type) {
              _Type.choice => '[text($source)]',
              _Type.yesno => '!!($source)',
              _ => 'text($source)',
            },
          },
        ];
      case 'add':
        if (list == null) {
          _listOf('button "$label"', to);
          return null;
        }
        final sources = <String, String>{};
        for (final item in _records(block['with'])) {
          final field = list.field('${item['field']}');
          if (field == null) continue;
          final source = _translated(
            'button "$label", field ${field.name}',
            item['value'],
            field,
          );
          if (source != null) sources[field.name] = source;
        }
        steps = _add(list, sources);
      case 'finish':
        if (list == null) {
          _listOf('button "$label"', to);
          return null;
        }
        final check = list.check;
        if (check == null) {
          _problems.add(
            'button "$label": finish needs a yesno field in the list "$to".',
          );
          return null;
        }
        final done = 'filter(state.$to, it.${check.name})';
        steps = [
          {
            'if': 'len($done) == 0',
            'then': [
              {'message': "'先にチェックを付けてください'"},
            ],
            'else': [
              {
                'each': done,
                'do': [
                  {'emit': '${to}_done', 'value': _portRecord(list, 'it')},
                ],
              },
              {'remove': '/$to', 'where': 'it.${check.name}'},
            ],
          },
        ];
      default:
        final value = _values[to];
        if (list == null && value == null) {
          _listOf('button "$label"', to);
          return null;
        }
        steps = [
          {'set': '/$to', 'value': _literal(_data[to])},
        ];
    }
    final name = 'button_${_handlers.length}';
    _handlers[name] = steps;
    return _part('Button', {
      'child': _part('Text', {'text': _sentence(label) ?? label}),
      if (primary) 'variant': 'primary',
      'action': {
        'event': {'name': name},
      },
    });
  }

  static final _call = RegExp(r'^[A-Za-z_]\w*\(.*\)$');

  /// The expression for the formula [source], which fills [field]. Small
  /// models forget the quotes around text, so for a text field whatever is
  /// not a formula is text.
  String? _translated(String where, Object? source, _Field field) {
    final text = displayText(source).trim();
    try {
      final formula = _names.translate(text).source;
      Expression.parse(formula);
      return formula;
    } on Exception catch (error) {
      if (field.type == _Type.text && !_call.hasMatch(text)) {
        return _quote(text);
      }
      if (field.type == _Type.choice) {
        final option = field.options.where(text.contains).firstOrNull;
        if (option != null) return _quote(option);
      }
      _problems.add('$where: $error');
      return null;
    }
  }

  /// Puts buttons next to each other as far as their labels fit a phone.
  List<String> _buttonRows(List<({String id, int length})> buttons) {
    final rows = <List<({String id, int length})>>[];
    for (final button in buttons) {
      final row = rows.lastOrNull;
      if (row != null) {
        final longest = [
          for (final b in [...row, button]) b.length,
        ].reduce(math.max);
        if (longest <= (row.length == 1 ? 9 : 4) && row.length < 3) {
          row.add(button);
          continue;
        }
      }
      rows.add([button]);
    }
    return [
      for (final row in rows)
        if (row.length == 1)
          row.single.id
        else
          _part('Row', {
            'children': [for (final button in row) _weighted(button.id)],
          }),
    ];
  }

  String _weighted(String id) {
    _components.firstWhere((c) => c['id'] == id)['weight'] = 1;
    return id;
  }

  // --- Timer ---------------------------------------------------------------

  List<String> _timer(Map<String, Object?> block) {
    final minutes = _values[block['of']];
    if (minutes == null || minutes.type != _Type.number) {
      _problems.add('timer: "${block['of']}" must be a number in values.');
      return const [];
    }
    if (_timers.isNotEmpty) {
      _problems.add('timer: an app can have only one.');
      return const [];
    }
    final list = _lists[block['to']];
    final task = _values.values.where((v) => v.type == _Type.text).firstOrNull;
    final name = _text(_blueprint, 'name', 'タイマー');
    final subject = task == null
        ? _quote(name)
        : 'state.${task.name} || ${_quote(name)}';
    final length = 'number(state.${minutes.name})';
    _data.addAll({
      'timer__running': false,
      'timer__ends': 0,
      'timer__left': null,
    });
    _computed.addAll({
      '/timer__length': 'max(1, round($length * 60))',
      '/timer__seconds': 'state.timer__left ?? state.timer__length',
      '/timer__elapsed': 'state.timer__length - state.timer__seconds',
      '/timer__clock':
          "pad(floor(state.timer__seconds / 60), 2) + ':' + "
          'pad(state.timer__seconds % 60, 2)',
      '/timer__toggle':
          "state.timer__running ? '一時停止' : "
          "state.timer__left == null ? 'スタート' : '再開'",
    });
    _handlers.addAll({
      'timer__start_stop': [
        {
          'if': 'state.timer__running',
          'then': [
            {'set': '/timer__running', 'value': 'false'},
          ],
          'else': [
            {
              'set': '/timer__ends',
              'value': 'now() + state.timer__seconds * 1000',
            },
            {'set': '/timer__left', 'value': 'state.timer__seconds'},
            {'set': '/timer__running', 'value': 'true'},
          ],
        },
      ],
      'timer__reset': [
        {'set': '/timer__running', 'value': 'false'},
        {'set': '/timer__left', 'value': 'null'},
      ],
      'timer__tick': [
        {
          'set': '/timer__left',
          'value': 'max(0, ceil((state.timer__ends - now()) / 1000))',
        },
        {
          'if': 'state.timer__left == 0',
          'then': [
            {'run': 'timer__reset'},
            {'message': "'時間になりました'"},
            if (list != null)
              ..._add(list, {
                if (list.ofType(_Type.text).firstOrNull case final field?)
                  field.name: subject,
                if (list.ofType(_Type.number).firstOrNull case final field?)
                  field.name: length,
              }),
            {'emit': 'timer_done', 'value': "{'内容': $subject, '分': $length}"},
          ],
        },
      ],
    });
    _timers.add({
      'every': 1,
      'run': 'timer__tick',
      'while': 'state.timer__running',
    });
    _outputs.add({
      'name': 'timer_done',
      'label': '時間になった',
      'kind': 'event',
      'type': 'record',
      'fields': {'内容': 'text', '分': 'number'},
    });
    String button(Object label, String handler, {bool primary = false}) =>
        _part('Button', {
          'child': _part('Text', {'text': label}),
          if (primary) 'variant': 'primary',
          'weight': 1,
          'action': {
            'event': {'name': handler},
          },
        });
    return [
      _part('Card', {
        'child': _column([
          _part('Text', {'text': _format(r'# ${/timer__clock}')}),
          _part('ProgressBar', {
            'value': {'@path': '/timer__elapsed'},
            'max': {'@path': '/timer__length'},
          }),
        ]),
      }),
      _part('Row', {
        'children': [
          button(
            {'@path': '/timer__toggle'},
            'timer__start_stop',
            primary: true,
          ),
          button('リセット', 'timer__reset'),
        ],
      }),
    ];
  }

  // --- Ports ---------------------------------------------------------------

  /// What each entered field of [list] is called towards other apps: its
  /// label, which the user sees when linking.
  Map<_Field, String> _portNames(_List list) {
    final names = <_Field, String>{};
    for (final field in list.entered) {
      final label = field.label.replaceAll(RegExp(r"['\\]"), '');
      names[field] = names.containsValue(label) || label.isEmpty
          ? field.name
          : label;
    }
    return names;
  }

  String _portRecord(_List list, String item) =>
      '{${[for (final MapEntry(key: field, value: name) in _portNames(list).entries) '${_quote(name)}: $item.${field.name}'].join(', ')}}';

  void _addPorts() {
    for (final list in _lists.values) {
      final fields = {
        for (final MapEntry(key: field, value: name) in _portNames(
          list,
        ).entries)
          name: field.portType.name,
      };
      if (fields.isEmpty) continue;
      Map<String, Object?> event(String name, String label) => {
        'name': name,
        'label': label,
        'kind': 'event',
        'type': 'record',
        'fields': fields,
      };
      if (list.check != null) {
        _outputs.add(event('${list.name}_done', '${list.label}（済んだもの）'));
      }
      _outputs.add(event('${list.name}_added', '${list.label}に追加したもの'));
      _inputs.add({
        ...event('${list.name}_add', '${list.label}に追加'),
        'handler': '${list.name}__receive',
      });
    }
    for (final formula in _formulas.values) {
      _outputs.add({
        'name': formula.name,
        'label': formula.label,
        'kind': 'value',
        'type': formula.isNumber ? 'number' : 'text',
        'path': '/${formula.name}',
      });
    }
    for (final value in _values.values) {
      if (value.type != _Type.number && value.type != _Type.text) continue;
      final port = {
        'name': value.name,
        'label': value.label,
        'kind': 'value',
        'type': value.type.name,
      };
      _outputs.add({...port, 'path': _shown(value.name)!.path});
      _inputs.add({...port, 'path': '/${value.name}'});
    }
  }
}
