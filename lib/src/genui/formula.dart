import '../runtime/expression.dart';

/// A formula cannot be understood. The message is worded for the model.
class FormulaException implements Exception {
  const FormulaException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A formula as the runtime's expression, and the names it [uses].
typedef Formula = ({String source, Set<String> uses});

/// Turns the formulas of a blueprint into expressions.
///
/// A formula says `sum(items, price)` where the runtime needs
/// `sum(state.items, it.price)`. What a name stands for follows from where it
/// is used, so the model does not have to know.
class FormulaNames {
  const FormulaNames({required this.values, required this.lists});

  /// The expression each value or earlier formula is read with.
  final Map<String, String> values;

  /// The fields of each list.
  final Map<String, Set<String>> lists;

  static const _perItem = {
    'filter', 'map', 'sum', 'avg', 'min', 'max', 'count', //
    'find', 'any', 'all', 'sort', 'group',
  };
  static const _aliases = {
    'average': 'avg', 'mean': 'avg', 'length': 'len', 'size': 'len', //
    'rand': 'random', 'int': 'floor', 'str': 'text', 'string': 'text',
  };
  static const _words = {'and': '&&', 'or': '||', 'not': '!'};
  static const _own = {
    'true', 'false', 'null', 'it', 'parent', 'index', 'state', //
  };

  static final _token = RegExp(
    r"\s+|'(?:[^'\\]|\\.)*'|\d+(?:\.\d+)?|[A-Za-z_][A-Za-z0-9_]*"
    r'|&&|\|\||\?\?|[=!<>]=+|[-+*/%<>!?:(),.\[\]{}=]',
  );

  Formula translate(String formula) {
    // A result in percent is sometimes written as one.
    final text = formula.trim().replaceFirst(RegExp(r'\s*[%;]$'), '');
    if (text.isEmpty) throw const FormulaException('the formula is empty.');
    final tokens = <String>[];
    for (var at = 0; at < text.length;) {
      final match = _token.matchAsPrefix(text, at);
      if (match == null) {
        throw FormulaException(
          'cannot read "${text.substring(at)}". Put text in single quotes.',
        );
      }
      if (match[0]!.trim().isNotEmpty) tokens.add(match[0]!);
      at = match.end;
    }

    final out = StringBuffer();
    final uses = <String>{};
    final open = <_Call>[];
    String? at(int i) => i >= 0 && i < tokens.length ? tokens[i] : null;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      switch (token) {
        case '(' || '[' || '{':
          open.add(
            _Call(token == '(' ? _aliases[at(i - 1)] ?? at(i - 1) : null),
          );
        case ')' || ']' || '}':
          if (open.isNotEmpty) open.removeLast();
        case ',':
          if (open.isNotEmpty) open.last.argument++;
        case '=' || '===':
          out.write(' == ');
          continue;
        case '!==':
          out.write(' != ');
          continue;
      }
      if (!RegExp('^[A-Za-z_]').hasMatch(token) || at(i - 1) == '.') {
        out.write(token.startsWith("'") || token == '.' ? token : ' $token ');
        if (token == '.') continue;
        continue;
      }
      if (_words[token] case final operator?) {
        out.write(' $operator ');
        continue;
      }
      if (at(i + 1) == '(') {
        final name = _aliases[token] ?? token;
        if (!expressionFunctions.containsKey(name)) {
          throw FormulaException('there is no function $token().');
        }
        out.write(name);
        continue;
      }
      // A key of a record.
      if (at(i + 1) == ':' && const {'{', ','}.contains(at(i - 1))) {
        out.write(token);
        continue;
      }
      if (_own.contains(token)) {
        out.write(token);
        continue;
      }
      if (_field(open, token) case final field?) {
        out.write(field);
        continue;
      }
      if (lists[token] case final fields?) {
        for (final call in open) {
          if (call.argument == 0) call.list ??= token;
        }
        final field = at(i + 2);
        if (at(i + 1) == '.' && fields.contains(field)) {
          out.write('map(state.$token, it.$field)');
          i += 2;
        } else {
          out.write('state.$token');
        }
        continue;
      }
      if (values[token] case final source?) {
        uses.add(token);
        out.write(source);
        continue;
      }
      final owner = lists.entries
          .where((list) => list.value.contains(token))
          .firstOrNull
          ?.key;
      throw FormulaException(
        owner != null
            ? '"$token" is a field of the list $owner. Use it inside sum, '
                  'count or another list function, as in sum($owner, $token).'
            : '"$token" is not declared. Add it to values, or use one of: '
                  '${[...values.keys, ...lists.keys].join(', ')}.',
      );
    }
    return (source: '$out'.trim(), uses: uses);
  }

  /// [name] as a field of the record a list function is looking at.
  String? _field(List<_Call> open, String name) {
    var item = 'it';
    for (final call in open.reversed) {
      if (!_perItem.contains(call.function) || call.argument == 0) continue;
      if (lists[call.list]?.contains(name) ?? false) return '$item.$name';
      if (item == 'parent') break;
      item = 'parent';
    }
    return null;
  }
}

class _Call {
  _Call(this.function);

  final String? function;
  int argument = 0;
  String? list;
}
