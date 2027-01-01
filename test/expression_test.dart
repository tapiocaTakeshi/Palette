import 'package:flutter_test/flutter_test.dart';
import 'package:palette/src/runtime/expression.dart';

void main() {
  final state = {
    'items': [
      {'name': '牛乳', 'price': 240, 'done': true},
      {'name': 'パン', 'price': 180, 'done': false},
      {'name': 'たまご', 'price': 298, 'done': false},
    ],
    'form': {'price': '1,200'},
    'days': ['2026-01-01', '2026-01-02'],
    'log': [
      {'date': '2026-01-02', 'n': 5},
      {'date': '2026-01-02', 'n': 7},
    ],
  };
  Object? eval(String source) => Expression.parse(source).evaluate(
    ExpressionScope(
      state: state,
      event: {'id': 'x'},
      now: () => DateTime(2026, 1, 31, 9, 5),
    ),
  );

  final cases = <String, Object?>{
    '1 + 2 * 3': 7,
    '(1 + 2) * 3': 9,
    '-2 + 5 % 3': 0,
    '10 / 4': 2.5,
    '10 / 5': 2,
    '1 / 0': 0,
    "'合計 ' + 3.0 + ' 点'": '合計 3 点',
    "1 == 1 && 'a' != 'b'": true,
    "'' || 'なし'": 'なし',
    'state.missing.deep ?? 4': 4,
    "1 > 2 ? 'a' : 2 > 1 ? 'b' : 'c'": 'b',
    'state.items[1].name': 'パン',
    'state.items[9].name': null,
    'state.items.length': 3,
    'sum(state.items, it.price)': 718,
    'sum(filter(state.items, !it.done), it.price)': 478,
    'count(state.items, it.done)': 1,
    'max(1, 5, 3)': 5,
    'min(state.items, it.price)': 180,
    'avg([])': 0,
    "join(map(sort(state.items, it.price, 'desc'), it.name), '/')": 'たまご/牛乳/パン',
    'find(state.items, it.price > 1000)': null,
    'number(state.form.price) + 1': 1201,
    "number('abc')": 0,
    "pad(floor(125 / 60), 2) + ':' + pad(125 % 60, 2)": '02:05',
    'round(3.14159, 2)': 3.14,
    "merge({a: 1, b: 2}, {b: 3})": {'a': 1, 'b': 3},
    'event.id': 'x',
    'today()': '2026-01-31',
    'time()': '09:05',
    "addDays('2026-01-31', 1)": '2026-02-01',
    "daysBetween('2026-01-31', '2026-03-01')": 29,
    "weekday('2026-01-31')": 6,
    'map(state.days, sum(filter(state.log, it.date == parent), it.n))': [0, 12],
    "group(state.log, it.date, it.n)": [
      {'key': '2026-01-02', 'count': 2, 'sum': 12},
    ],
    "slice('2026-01-31', 5)": '01-31',
    'slice([1, 2, 3], -2)': [2, 3],
    "contains(state.days, '2026-01-02')": true,
  };
  cases.forEach((source, expected) {
    test(source, () => expect(eval(source), expected));
  });

  for (final source in [
    '1 +',
    'foo',
    'foo(1)',
    'sum()',
    'state.items.map(x)',
    "'open",
    'a = 1',
    'filter(state.items, x => x)',
    '(' * 500,
    '!' * 500,
  ]) {
    test('rejects ${source.length > 40 ? source.substring(0, 5) : source}', () {
      expect(
        () => Expression.parse(source),
        throwsA(isA<ExpressionException>()),
      );
    });
  }

  test('stops an expression that takes too long', () {
    const source = 'map(range(1000), map(range(1000), map(range(1000), it)))';
    expect(() => eval(source), throwsA(isA<ExpressionException>()));
  });
}
