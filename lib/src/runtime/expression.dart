import 'dart:math' as math;

/// An expression that could not be parsed or evaluated.
class ExpressionException implements Exception {
  const ExpressionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The values an expression can read.
///
/// [state] is the mini app's whole data model and [event] the payload of the
/// event being handled. [it] and [index] are set inside list functions such
/// as `filter` and inside `each` steps, where [parent] is the `it` of the one
/// around them.
class ExpressionScope {
  const ExpressionScope({
    required this.state,
    this.event = const <String, Object?>{},
    this.it,
    this.parent,
    this.index,
    this.now = DateTime.now,
  });

  final Object? state;
  final Object? event;
  final Object? it;
  final Object? parent;
  final int? index;
  final DateTime Function() now;

  ExpressionScope withItem(Object? item, int index) => ExpressionScope(
    state: state,
    event: event,
    it: item,
    parent: it,
    index: index,
    now: now,
  );
}

/// A parsed expression of the small language mini apps write their logic in.
///
/// The language has no assignment, no loops and no access to anything outside
/// its [ExpressionScope], so an expression written by a model can at worst
/// give a wrong value. Evaluation stops after [maxOperations].
class Expression {
  Expression._(this.source, this._root);

  /// Parses [source], or throws an [ExpressionException].
  factory Expression.parse(String source) {
    final cached = _cache[source];
    if (cached != null) return cached;
    final expression = Expression._(source, _Parser(source).parse());
    if (_cache.length >= 2000) _cache.clear();
    return _cache[source] = expression;
  }

  static final Map<String, Expression> _cache = {};

  static const int maxOperations = 200000;

  final String source;
  final _Node _root;

  Object? evaluate(ExpressionScope scope) {
    try {
      return _root.eval(scope, _Budget(maxOperations));
    } on ExpressionException catch (error) {
      throw ExpressionException('${error.message} (式: $source)');
    }
  }
}

/// The names callable from an expression, with a signature for the prompt.
const Map<String, String> expressionFunctions = {
  'filter': 'filter(list, condition using it)',
  'map': 'map(list, expression using it)',
  'sum': 'sum(list[, number using it])',
  'avg': 'avg(list[, number using it])',
  'min': 'min(list[, number using it]) or min(a, b, ...)',
  'max': 'max(list[, number using it]) or max(a, b, ...)',
  'count': 'count(list[, condition using it])',
  'find': 'find(list, condition using it) → first match or null',
  'any': 'any(list, condition using it)',
  'all': 'all(list, condition using it)',
  'sort': "sort(list, key using it[, 'desc'])",
  'group':
      'group(list, key using it[, number using it]) → '
      '[{key, count, sum}] in first-seen order',
  'reverse': 'reverse(list)',
  'slice': 'slice(list or text, start[, end])',
  'first': 'first(list)',
  'last': 'last(list)',
  'concat': 'concat(listA, listB, ...)',
  'range': 'range(n) → [0..n-1], n ≤ 1000',
  'join': 'join(list, separator)',
  'split': 'split(text, separator)',
  'contains': 'contains(list or text, value)',
  'merge': 'merge(recordA, recordB) → B wins',
  'len': 'len(list or text)',
  'round': 'round(x[, decimals])',
  'floor': 'floor(x)',
  'ceil': 'ceil(x)',
  'abs': 'abs(x)',
  'pow': 'pow(x, y)',
  'sqrt': 'sqrt(x)',
  'random': 'random() → 0 ≤ x < 1',
  'number': 'number(text) → number, 0 if it is not one',
  'text': 'text(x)',
  'pad': "pad(x, width) → pad(5, 2) is '05'",
  'trim': 'trim(text)',
  'upper': 'upper(text)',
  'lower': 'lower(text)',
  'replace': 'replace(text, from, to)',
  'id': 'id() → a new unique id',
  'now': 'now() → milliseconds since the epoch',
  'today': "today() → '2026-01-31'",
  'time': "time() → '09:05'",
  'addDays': "addDays('2026-01-31', 1) → '2026-02-01'",
  'daysBetween': 'daysBetween(dateA, dateB) → B minus A in days',
  'month': "month('2026-01-31') → '2026-01'",
  'weekday': 'weekday(date) → 1 Monday .. 7 Sunday',
};

/// Whether [a] and [b] are equal JSON values.
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (e) => b.containsKey(e.key) && jsonEquals(e.value, b[e.key]),
        );
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// A copy of the JSON value [value] that later changes to it do not reach.
Object? jsonCopy(Object? value) => switch (value) {
  final Map<Object?, Object?> map => <String, Object?>{
    for (final entry in map.entries) '${entry.key}': jsonCopy(entry.value),
  },
  final List<Object?> list => [for (final item in list) jsonCopy(item)],
  _ => value,
};

/// The truth of [value] as in JavaScript: null, false, 0 and '' are false.
bool isTruthy(Object? value) => switch (value) {
  null => false,
  final bool b => b,
  final num n => n != 0,
  final String s => s.isNotEmpty,
  _ => true,
};

/// [value] as shown to a person, without a trailing `.0`.
String displayText(Object? value) => switch (value) {
  null => '',
  final String s => s,
  final double d when d.isFinite && d == d.roundToDouble() => d.toStringAsFixed(
    0,
  ),
  final List<Object?> l => l.map(displayText).join(', '),
  _ => '$value',
};

/// [value] as a number. Null and text that is not a number are 0.
num toNumber(Object? value) => switch (value) {
  final num n => n,
  final bool b => b ? 1 : 0,
  final String s => num.tryParse(s.trim().replaceAll(',', '')) ?? 0,
  _ => 0,
};

class _Budget {
  _Budget(this.left);

  int left;

  void spend() {
    if (--left < 0) throw const ExpressionException('計算が長すぎます');
  }
}

// --- Syntax tree -----------------------------------------------------------

sealed class _Node {
  const _Node();

  Object? eval(ExpressionScope scope, _Budget budget) {
    budget.spend();
    return compute(scope, budget);
  }

  Object? compute(ExpressionScope scope, _Budget budget);
}

class _Literal extends _Node {
  const _Literal(this.value);
  final Object? value;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) => value;
}

class _Variable extends _Node {
  const _Variable(this.name);
  final String name;

  static const names = {'state', 'event', 'it', 'parent', 'index'};

  @override
  Object? compute(ExpressionScope scope, _Budget budget) => switch (name) {
    'state' => scope.state,
    'event' => scope.event,
    'it' => scope.it,
    'parent' => scope.parent,
    _ => scope.index,
  };
}

class _ListLiteral extends _Node {
  const _ListLiteral(this.items);
  final List<_Node> items;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) => [
    for (final item in items) item.eval(scope, budget),
  ];
}

class _RecordLiteral extends _Node {
  const _RecordLiteral(this.entries);
  final Map<String, _Node> entries;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) => <String, Object?>{
    for (final entry in entries.entries)
      entry.key: entry.value.eval(scope, budget),
  };
}

class _Member extends _Node {
  const _Member(this.target, this.key);
  final _Node target;
  final _Node key;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) {
    final object = target.eval(scope, budget);
    final name = key.eval(scope, budget);
    if (object is Map) return object[displayText(name)];
    if (object is List) {
      if (name == 'length') return object.length;
      if (name is! num) return null;
      final i = name.toInt();
      return i >= 0 && i < object.length ? object[i] : null;
    }
    if (object is String && name == 'length') return object.length;
    return null;
  }
}

class _Unary extends _Node {
  const _Unary(this.operator, this.operand);
  final String operator;
  final _Node operand;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) {
    final value = operand.eval(scope, budget);
    return operator == '!' ? !isTruthy(value) : -toNumber(value);
  }
}

class _Conditional extends _Node {
  const _Conditional(this.condition, this.then, this.otherwise);
  final _Node condition;
  final _Node then;
  final _Node otherwise;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) =>
      (isTruthy(condition.eval(scope, budget)) ? then : otherwise).eval(
        scope,
        budget,
      );
}

class _Binary extends _Node {
  const _Binary(this.operator, this.left, this.right);
  final String operator;
  final _Node left;
  final _Node right;

  @override
  Object? compute(ExpressionScope scope, _Budget budget) {
    final a = left.eval(scope, budget);
    switch (operator) {
      case '&&':
        return isTruthy(a) ? right.eval(scope, budget) : a;
      case '||':
        return isTruthy(a) ? a : right.eval(scope, budget);
      case '??':
        return a ?? right.eval(scope, budget);
    }
    final b = right.eval(scope, budget);
    switch (operator) {
      case '==':
        return jsonEquals(a, b);
      case '!=':
        return !jsonEquals(a, b);
      case '<':
        return _compare(a, b) < 0;
      case '<=':
        return _compare(a, b) <= 0;
      case '>':
        return _compare(a, b) > 0;
      case '>=':
        return _compare(a, b) >= 0;
      case '+':
        if (a is String || b is String) return displayText(a) + displayText(b);
        return _finite(toNumber(a) + toNumber(b));
      case '-':
        return _finite(toNumber(a) - toNumber(b));
      case '*':
        return _finite(toNumber(a) * toNumber(b));
      case '/':
        final divisor = toNumber(b);
        return divisor == 0 ? 0 : _finite(toNumber(a) / divisor);
      default:
        final divisor = toNumber(b);
        return divisor == 0 ? 0 : _finite(toNumber(a) % divisor);
    }
  }
}

/// [value] as an int when it is whole, so that it shows without decimals.
/// Infinity and NaN, which JSON cannot hold, are 0.
num _finite(num value) {
  if (!value.isFinite) return 0;
  if (value is int) return value;
  return value == value.roundToDouble() && value.abs() < 9007199254740992
      ? value.toInt()
      : value;
}

int _compare(Object? a, Object? b) => a is String && b is String
    ? a.compareTo(b)
    : toNumber(a).compareTo(toNumber(b));

int _idCounter = 0;
final math.Random _random = math.Random();

class _Call extends _Node {
  const _Call(this.name, this.args);
  final String name;
  final List<_Node> args;

  /// How many arguments each function takes at least and at most.
  static const arity = <String, (int, int)>{
    'filter': (2, 2),
    'map': (2, 2),
    'sum': (1, 2),
    'avg': (1, 2),
    'min': (1, 99),
    'max': (1, 99),
    'count': (1, 2),
    'find': (2, 2),
    'any': (2, 2),
    'all': (2, 2),
    'sort': (2, 3),
    'group': (2, 3),
    'reverse': (1, 1),
    'slice': (2, 3),
    'first': (1, 1),
    'last': (1, 1),
    'concat': (1, 99),
    'range': (1, 1),
    'join': (2, 2),
    'split': (2, 2),
    'contains': (2, 2),
    'merge': (2, 99),
    'len': (1, 1),
    'round': (1, 2),
    'floor': (1, 1),
    'ceil': (1, 1),
    'abs': (1, 1),
    'pow': (2, 2),
    'sqrt': (1, 1),
    'random': (0, 0),
    'number': (1, 1),
    'text': (1, 1),
    'pad': (2, 2),
    'trim': (1, 1),
    'upper': (1, 1),
    'lower': (1, 1),
    'replace': (3, 3),
    'id': (0, 0),
    'now': (0, 0),
    'today': (0, 0),
    'time': (0, 0),
    'addDays': (2, 2),
    'daysBetween': (2, 2),
    'month': (1, 1),
    'weekday': (1, 1),
  };

  @override
  Object? compute(ExpressionScope scope, _Budget budget) {
    Object? arg(int i) => args[i].eval(scope, budget);
    String textArg(int i) => displayText(arg(i));
    num numberArg(int i) => toNumber(arg(i));
    List<Object?> listArg(int i) => switch (arg(i)) {
      null => const [],
      final List<Object?> l => l,
      _ => throw ExpressionException('$name にはリストが必要です'),
    };

    /// Evaluates argument [i] once for each item, with `it` and `index` set.
    List<Object?> perItem(List<Object?> list, int i) => [
      for (var n = 0; n < list.length; n++)
        args[i].eval(scope.withItem(list[n], n), budget),
    ];

    List<num> numbers() {
      final first = arg(0);
      if (first is! List && args.length > 1) {
        return [for (var i = 0; i < args.length; i++) numberArg(i)];
      }
      final list = first is List<Object?> ? first : [?first];
      return (args.length > 1 ? perItem(list, 1) : list).map(toNumber).toList();
    }

    DateTime dateArg(int i) {
      final text = textArg(i);
      return DateTime.tryParse(text) ??
          (throw ExpressionException('「$text」は日付ではありません'));
    }

    switch (name) {
      case 'filter':
        final list = listArg(0);
        final keep = perItem(list, 1);
        return [
          for (var i = 0; i < list.length; i++)
            if (isTruthy(keep[i])) list[i],
        ];
      case 'map':
        return perItem(listArg(0), 1);
      case 'sum':
        return _finite(numbers().fold<num>(0, (a, b) => a + b));
      case 'avg':
        final values = numbers();
        return values.isEmpty
            ? 0
            : _finite(values.fold<num>(0, (a, b) => a + b) / values.length);
      case 'min':
        final values = numbers();
        return values.isEmpty ? 0 : values.reduce(math.min);
      case 'max':
        final values = numbers();
        return values.isEmpty ? 0 : values.reduce(math.max);
      case 'count':
        final list = listArg(0);
        return args.length == 1
            ? list.length
            : perItem(list, 1).where(isTruthy).length;
      case 'find':
        final list = listArg(0);
        final at = perItem(list, 1).indexWhere(isTruthy);
        return at < 0 ? null : list[at];
      case 'any':
        return perItem(listArg(0), 1).any(isTruthy);
      case 'all':
        return perItem(listArg(0), 1).every(isTruthy);
      case 'sort':
        final list = listArg(0);
        final keys = perItem(list, 1);
        final sign = args.length > 2 && arg(2) == 'desc' ? -1 : 1;
        final order = List.generate(list.length, (i) => i)
          ..sort((a, b) {
            final byKey = sign * _compare(keys[a], keys[b]);
            return byKey != 0 ? byKey : a - b;
          });
        return [for (final i in order) list[i]];
      case 'group':
        final list = listArg(0);
        final keys = perItem(list, 1);
        final values = args.length > 2 ? perItem(list, 2) : null;
        final groups = <String, Map<String, Object?>>{};
        for (var i = 0; i < list.length; i++) {
          final group = groups.putIfAbsent(
            displayText(keys[i]),
            () => {'key': keys[i], 'count': 0, 'sum': 0},
          );
          group['count'] = toNumber(group['count']) + 1;
          group['sum'] = _finite(
            toNumber(group['sum']) + toNumber(values?[i] ?? 0),
          );
        }
        return groups.values.toList();
      case 'reverse':
        return listArg(0).reversed.toList();
      case 'slice':
        final value = arg(0);
        final length = value is List ? value.length : displayText(value).length;
        int bound(int i) {
          final n = numberArg(i).toInt();
          return (n < 0 ? length + n : n).clamp(0, length);
        }
        final start = bound(1);
        final end = math.max(start, args.length > 2 ? bound(2) : length);
        return value is List
            ? value.sublist(start, end)
            : displayText(value).substring(start, end);
      case 'first':
        return listArg(0).firstOrNull;
      case 'last':
        return listArg(0).lastOrNull;
      case 'concat':
        return [for (var i = 0; i < args.length; i++) ...listArg(i)];
      case 'range':
        return List<Object?>.generate(
          numberArg(0).toInt().clamp(0, 1000),
          (i) => i,
        );
      case 'join':
        return listArg(0).map(displayText).join(textArg(1));
      case 'split':
        return textArg(0).split(textArg(1));
      case 'contains':
        final value = arg(0);
        final wanted = arg(1);
        return value is List
            ? value.any((item) => jsonEquals(item, wanted))
            : displayText(value).contains(displayText(wanted));
      case 'merge':
        final merged = <String, Object?>{};
        for (var i = 0; i < args.length; i++) {
          final part = arg(i);
          if (part is Map) {
            part.forEach((key, value) => merged['$key'] = value);
          }
        }
        return merged;
      case 'len':
        final value = arg(0);
        return value is List ? value.length : displayText(value).length;
      case 'round':
        final digits = args.length > 1 ? numberArg(1).toInt().clamp(0, 10) : 0;
        final factor = math.pow(10, digits);
        return _finite((numberArg(0) * factor).round() / factor);
      case 'floor':
        return numberArg(0).floor();
      case 'ceil':
        return numberArg(0).ceil();
      case 'abs':
        return numberArg(0).abs();
      case 'pow':
        return _finite(math.pow(numberArg(0), numberArg(1)));
      case 'sqrt':
        return _finite(math.sqrt(math.max(0, numberArg(0))));
      case 'random':
        return _random.nextDouble();
      case 'number':
        return _finite(numberArg(0));
      case 'text':
        return textArg(0);
      case 'pad':
        return textArg(0).padLeft(numberArg(1).toInt().clamp(0, 100), '0');
      case 'trim':
        return textArg(0).trim();
      case 'upper':
        return textArg(0).toUpperCase();
      case 'lower':
        return textArg(0).toLowerCase();
      case 'replace':
        return textArg(0).replaceAll(textArg(1), textArg(2));
      case 'id':
        final stamp = scope.now().microsecondsSinceEpoch.toRadixString(36);
        return '$stamp-${_idCounter++}-${_random.nextInt(1 << 20)}';
      case 'now':
        return scope.now().millisecondsSinceEpoch;
      case 'today':
        return _isoDate(scope.now());
      case 'time':
        final now = scope.now();
        return '${'${now.hour}'.padLeft(2, '0')}:'
            '${'${now.minute}'.padLeft(2, '0')}';
      case 'addDays':
        final date = dateArg(0);
        return _isoDate(
          DateTime(date.year, date.month, date.day + numberArg(1).toInt()),
        );
      case 'month':
        return _isoDate(dateArg(0)).substring(0, 7);
      case 'daysBetween':
        final a = dateArg(0);
        final b = dateArg(1);
        return DateTime.utc(
          b.year,
          b.month,
          b.day,
        ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
      default:
        return dateArg(0).weekday;
    }
  }
}

String _isoDate(DateTime date) =>
    '${'${date.year}'.padLeft(4, '0')}-'
    '${'${date.month}'.padLeft(2, '0')}-'
    '${'${date.day}'.padLeft(2, '0')}';

// --- Parser ----------------------------------------------------------------

enum _TokenKind { number, string, name, symbol, end }

class _Token {
  const _Token(this.kind, this.text, this.at);
  final _TokenKind kind;
  final String text;
  final int at;
}

class _Parser {
  _Parser(this.source) : _tokens = _tokenize(source);

  final String source;
  final List<_Token> _tokens;
  int _at = 0;
  int _depth = 0;

  static final _space = RegExp(r'\s+');
  static final _number = RegExp(r'\d+(\.\d+)?');
  static final _name = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*', unicode: true);
  static final _symbol = RegExp(
    r'===|!==|==|!=|<=|>=|&&|\|\||\?\?|[-+*/%<>!?:.,()\[\]{}]',
  );

  static List<_Token> _tokenize(String source) {
    final tokens = <_Token>[];
    var i = 0;
    while (i < source.length) {
      final space = _space.matchAsPrefix(source, i);
      if (space != null) {
        i = space.end;
        continue;
      }
      final char = source[i];
      if (char == "'" || char == '"') {
        final text = StringBuffer();
        var j = i + 1;
        while (j < source.length && source[j] != char) {
          if (source[j] == r'\' && j + 1 < source.length) {
            j++;
            text.write(switch (source[j]) {
              'n' => '\n',
              't' => '\t',
              final other => other,
            });
          } else {
            text.write(source[j]);
          }
          j++;
        }
        if (j >= source.length) {
          throw ExpressionException('文字列が閉じていません: $source');
        }
        tokens.add(_Token(_TokenKind.string, '$text', i));
        i = j + 1;
        continue;
      }
      final (match, kind) = switch (_number.matchAsPrefix(source, i)) {
        final Match m => (m, _TokenKind.number),
        null => switch (_name.matchAsPrefix(source, i)) {
          final Match m => (m, _TokenKind.name),
          null => (_symbol.matchAsPrefix(source, i), _TokenKind.symbol),
        },
      };
      if (match == null) {
        throw ExpressionException('「$char」は式に使えません (${i + 1}文字目): $source');
      }
      tokens.add(_Token(kind, match[0]!, i));
      i = match.end;
    }
    tokens.add(_Token(_TokenKind.end, '', source.length));
    return tokens;
  }

  _Node parse() {
    final node = _expression();
    if (_peek.kind != _TokenKind.end) _unexpected();
    return node;
  }

  _Token get _peek => _tokens[_at];

  bool _accept(String symbol) {
    if (_peek.kind != _TokenKind.symbol || _peek.text != symbol) return false;
    _at++;
    return true;
  }

  void _expect(String symbol) {
    if (!_accept(symbol)) _unexpected('「$symbol」が必要です');
  }

  Never _unexpected([String? hint]) {
    final token = _peek;
    final what = token.kind == _TokenKind.end ? '式の終わり' : '「${token.text}」';
    throw ExpressionException(
      '$whatが予期しない位置にあります (${token.at + 1}文字目)'
      '${hint == null ? '' : '。$hint'}: $source',
    );
  }

  _Node _expression() {
    if (++_depth > 60) throw ExpressionException('式の入れ子が深すぎます: $source');
    final condition = _binary(0);
    _Node result = condition;
    if (_accept('?')) {
      final then = _expression();
      _expect(':');
      result = _Conditional(condition, then, _expression());
    }
    _depth--;
    return result;
  }

  /// Binary operators from the loosest to the tightest.
  static const _levels = [
    ['??'],
    ['||'],
    ['&&'],
    ['==', '!=', '===', '!=='],
    ['<', '<=', '>', '>='],
    ['+', '-'],
    ['*', '/', '%'],
  ];

  _Node _binary(int level) {
    if (level == _levels.length) return _unary();
    var left = _binary(level + 1);
    while (_peek.kind == _TokenKind.symbol &&
        _levels[level].contains(_peek.text)) {
      final operator = switch (_tokens[_at++].text) {
        '===' => '==',
        '!==' => '!=',
        final other => other,
      };
      left = _Binary(operator, left, _binary(level + 1));
    }
    return left;
  }

  _Node _unary() {
    for (final operator in const ['!', '-']) {
      if (_accept(operator)) {
        if (++_depth > 60) _unexpected('式の入れ子が深すぎます');
        final operand = _unary();
        _depth--;
        return _Unary(operator, operand);
      }
    }
    var node = _primary();
    while (true) {
      if (_accept('.')) {
        final name = _peek;
        if (name.kind != _TokenKind.name) _unexpected('項目名が必要です');
        _at++;
        if (_peek.text == '(' && _peek.kind == _TokenKind.symbol) {
          _unexpected('メソッドは使えません。${name.text}(...) の形の関数を使ってください');
        }
        node = _Member(node, _Literal(name.text));
      } else if (_accept('[')) {
        final key = _expression();
        _expect(']');
        node = _Member(node, key);
      } else {
        return node;
      }
    }
  }

  _Node _primary() {
    final token = _peek;
    switch (token.kind) {
      case _TokenKind.number:
        _at++;
        return _Literal(num.parse(token.text));
      case _TokenKind.string:
        _at++;
        return _Literal(token.text);
      case _TokenKind.name:
        _at++;
        switch (token.text) {
          case 'true':
            return const _Literal(true);
          case 'false':
            return const _Literal(false);
          case 'null' || 'undefined':
            return const _Literal(null);
        }
        if (_accept('(')) return _call(token.text);
        if (_Variable.names.contains(token.text)) return _Variable(token.text);
        throw ExpressionException(
          '「${token.text}」という変数はありません。使えるのは state, event, it, parent, index です: '
          '$source',
        );
      case _TokenKind.symbol:
        if (_accept('(')) {
          final inner = _expression();
          _expect(')');
          return inner;
        }
        if (_accept('[')) return _ListLiteral(_sequence(']'));
        if (_accept('{')) return _record();
        _unexpected();
      case _TokenKind.end:
        _unexpected();
    }
  }

  _Node _call(String name) {
    final arity = _Call.arity[name];
    if (arity == null) {
      throw ExpressionException('「$name」という関数はありません: $source');
    }
    final args = _sequence(')');
    if (args.length < arity.$1 || args.length > arity.$2) {
      throw ExpressionException(
        '$name の引数の数が違います (${expressionFunctions[name]}): $source',
      );
    }
    return _Call(name, args);
  }

  List<_Node> _sequence(String close) {
    final items = <_Node>[];
    while (!_accept(close)) {
      if (items.isNotEmpty) {
        _expect(',');
        if (_accept(close)) break;
      }
      items.add(_expression());
    }
    return items;
  }

  _Node _record() {
    final entries = <String, _Node>{};
    while (!_accept('}')) {
      if (entries.isNotEmpty) {
        _expect(',');
        if (_accept('}')) break;
      }
      final key = _peek;
      if (key.kind != _TokenKind.name && key.kind != _TokenKind.string) {
        _unexpected('項目名が必要です');
      }
      _at++;
      _expect(':');
      entries[key.text] = _expression();
    }
    return _RecordLiteral(entries);
  }
}
