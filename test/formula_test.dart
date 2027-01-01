import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/genui/formula.dart';
import 'package:palette/src/runtime/expression.dart';

void main() {
  const names = FormulaNames(
    values: {'goal': 'number(state.goal)', 'total': 'state.total'},
    lists: {
      'items': {'date', 'price', 'done', 'kind'},
      'others': {'date', 'size'},
    },
  );
  final state = {
    'goal': '10',
    'total': 6,
    'items': [
      {'date': '2026-01-01', 'price': 2, 'done': true, 'kind': 'a'},
      {'date': '2026-01-02', 'price': 4, 'done': false, 'kind': 'b'},
    ],
    'others': [
      {'date': '2026-01-02', 'size': 5},
    ],
  };
  Object? run(String formula) =>
      Expression.parse(names.translate(formula).source)
          .evaluate(ExpressionScope(state: state, event: null));

  for (final (formula, expected) in <(String, Object)>[
    ('total / goal * 100', 60),
    ('total / goal * 100 %', 60),
    ('sum(items, price)', 6),
    ('sum(items.price)', 6),
    ("sum(filter(items, kind == 'a'), price)", 2),
    ("sum(filter(items, kind = 'a' and done), price)", 2),
    ('count(items)', 2),
    ('count(items, !done)', 1),
    ('count(items, price > goal - 7)', 1),
    ("find(items, kind == 'b').price", 4),
    ('average(items, price)', 3),
    ('sum(items, sum(filter(others, date == parent.date), size))', 5),
    ('goal - last(items).price', 6),
    ("total > 5 ? 'many' : 'few'", 'many'),
  ]) {
    test(formula, () => expect(run(formula), expected));
  }

  for (final (formula, message) in [
    ('totals + 1', 'not declared'),
    ('price * 2', 'field of the list items'),
    ('group_by(items, kind)', 'no function'),
    ('合計 + 1', 'single quotes'),
    ('', 'empty'),
  ]) {
    test('explains "$formula"', () {
      expect(
        () => names.translate(formula),
        throwsA(
          isA<FormulaException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    });
  }
}
