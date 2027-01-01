import 'dart:convert';

import '../model/looks.dart';

/// Teaches a small model to write blueprints.
///
/// A phone reads this at a few hundred tokens a second and keeps it cached
/// after that, so it is short and holds nothing that changes.
String blueprintSystemPrompt(List<Map<String, Object?>> examples) =>
    '''
You design small phone apps. Given a request, write one blueprint as JSON. Palette builds the app from it. Write every label in the language of the request.

values: single things the app remembers, that the user types in or buttons change.
  type: number, text, yesno, date, or choice (needs options). start is the first value, as text. unit is shown after numbers, such as 円 or ml.
lists: collections of records the user adds to. Each record also gets a "date", the day it was added, so never add a field for it. Only a to-do list or checklist has a yesno field "done".
formulas: read-only results that update by themselves. Use names of values, lists, fields and earlier formulas.
  + - * / % == != < > <= >= && || ! and a ? b : c. Text goes in 'single quotes'.
  sum(list, field) avg(list, field) max(list, field) min(list, field) count(list) count(list, condition) filter(list, condition) find(list, condition).field
  round(x, digits) floor(x) ceil(x) abs(x) random() today()
  Today's total: sum(filter(list, date == today()), field)
  Newest record: last(list).field
  This month: count(list, month(date) == month(today()))
  Not done yet: count(list, !done)
  Percent: round(a / b * 100)
  Dice: floor(random() * 6) + 1
screen: the blocks from top to bottom. Most important result first.
  big: a value or formula in large type. "of": its name.
  text: a sentence. Put {name} where a value or formula goes.
  progress: a bar. "of" compared with "max", both names.
  input: a field to edit a value.
  form: fields to add a record to a list.
  list: the records of a list, each with a delete button, and a checkbox if there is a yesno field.
  chart: bars per "by", which is date or a text or choice field. "value" is a number field, or count.
  timer: a countdown with start and reset. "of": a number value with the minutes. "to": the list that gets a record when it ends, or "". It brings its own buttons, so add none for it.
  button: "do" is one of
    set: gives the value named in "to" the result of the formula "value".
    add: adds a record to the list in "to", with formulas in "with".
    finish: removes the checked records from the list in "to" and reports them as done.
    clear: empties the list in "to".

Rules:
- Make only what the request needs. Every list needs a list block and a way to add to it.
- Names are short English words: lower case letters, digits and _. Each name is used once.
- Do not show the same thing twice.
- A name in "of", "max", "to" or a formula must be declared in values, lists or formulas.
- To count how often something happens, give a button that adds a record, and count the records.
- A calculator has values with an input block each, and formulas.

${[for (final e in examples) 'Request: ${e['request']}\n${jsonEncode(e['blueprint'])}'].join('\n\n')}
''';

/// Describes what [blueprintGrammar] would enforce, for models that run where
/// it cannot be used.
final String blueprintForm =
    '''
Reply with the JSON alone: no explanation, no code fence. It has exactly these keys, in this order:
{"name", "description", "icon", "color",
 "values": [{"name", "label", "type", "options" (choice only), "start", "unit"}],
 "lists": [{"name", "label", "fields": [{"name", "label", "type", "options" (choice only), "unit"}]}],
 "formulas": [{"name", "label", "formula", "unit"}],
 "screen": [blocks],
 "links": [{"app", "direction": "send" or "receive"}] (only when asked to connect apps)}
icon is one of: ${appIcons.join(', ')}
color is one of: ${appColors.join(', ')}
Blocks:
{"block":"big","of"} {"block":"text","text"} {"block":"progress","of","max"} {"block":"input","of"} {"block":"form","of"} {"block":"list","of"}
{"block":"chart","of","by","value"} {"block":"timer","of","to"}
{"block":"button","label","do":"set","to","value"} {"block":"button","label","do":"add","to","with":[{"field","value"}]}
{"block":"button","label","do":"finish","to"} {"block":"button","label","do":"clear","to"}
Every value is a string, also numbers and formulas: "start":"8", "value":"score + 1".
''';

/// What the model is asked, in the user's words.
String blueprintRequest(
  String request, {
  Map<String, Object?>? current,
  List<String> apps = const [],
}) => [
  if (current != null)
    'This is the app now:\n${jsonEncode(current)}\n'
        'Write the whole blueprint again with this change. Keep everything '
        'else, and keep the names.',
  if (apps.isNotEmpty)
    'In "links", name the app to connect to. send: this app sends its records '
        'or results there. receive: this app gets them from there.',
  'Request: $request',
].join('\n\n');

/// A GBNF grammar that only blueprints fit. llama.cpp keeps the model to it,
/// so the reply always parses and always has every key.
///
/// [apps] are the names of the apps this one may be linked to.
String blueprintGrammar({List<String> apps = const []}) {
  String literal(String text) => jsonEncode(jsonEncode(text));
  String oneOf(Iterable<String> options) => options.map(literal).join(' | ');

  /// An object with exactly [fields], in order, as key and rule.
  String object(List<(String, String)> fields) =>
      '"{" ${[for (final (key, rule) in fields) '"\\"$key\\":" $rule'].join(' "," ')} "}"';
  String list(String rule, int max, {int min = 0}) => min == 0
      ? '"[" ( $rule ( "," $rule ){0,${max - 1}} )? "]"'
      : '"[" $rule ( "," $rule ){${min - 1},${max - 1}} "]"';

  final blocks = {
    'big': [('of', 'name')],
    'text': [('text', 'sentence')],
    'progress': [('of', 'name'), ('max', 'name')],
    'input': [('of', 'name')],
    'form': [('of', 'name')],
    'list': [('of', 'name')],
    'chart': [('of', 'name'), ('by', 'name'), ('value', 'name')],
    'timer': [('of', 'name'), ('to', 'maybe-name')],
  };
  final buttons = {
    'set': [('to', 'name'), ('value', 'formula')],
    'add': [('to', 'name'), ('with', 'withs')],
    'finish': [('to', 'name')],
    'clear': [('to', 'name')],
  };
  return [
    'root ::= ${object([
      ('name', 'label'), ('description', 'sentence'), //
      ('icon', 'icon'), ('color', 'color'),
      ('values', 'values'), ('lists', 'lists'),
      ('formulas', 'formulas'), ('screen', 'screen'),
      if (apps.isNotEmpty) ('links', 'links'),
    ])}',
    'icon ::= ${oneOf(appIcons)}',
    'color ::= ${oneOf(appColors)}',
    'values ::= ${list('value', 8)}',
    'value ::= ${object([('name', 'name'), ('label', 'label'), ('type', 'type')]).replaceFirst(RegExp(r' "}"$'), '')} ( ",\\"options\\":" options )? '
        '",\\"start\\":" short ",\\"unit\\":" short "}"',
    'lists ::= ${list('list', 3)}',
    'list ::= ${object([
      ('name', 'name'), ('label', 'label'), ('fields', 'fields'), //
    ])}',
    'fields ::= ${list('field', 6, min: 1)}',
    'field ::= ${object([('name', 'name'), ('label', 'label'), ('type', 'type')]).replaceFirst(RegExp(r' "}"$'), '')} ( ",\\"options\\":" options )? '
        '",\\"unit\\":" short "}"',
    'formulas ::= ${list('formula-of', 8)}',
    'formula-of ::= ${object([
      ('name', 'name'), ('label', 'label'), //
      ('formula', 'formula'), ('unit', 'short'),
    ])}',
    'screen ::= ${list('block', 12, min: 1)}',
    'block ::= ${[
      for (final MapEntry(:key, :value) in blocks.entries) '"{\\"block\\":\\"$key\\"," ${object(value).substring(4)}',
      '"{\\"block\\":\\"button\\",\\"label\\":" label ",\\"do\\":" ( ${[for (final MapEntry(:key, :value) in buttons.entries) '"\\"$key\\"," ${object(value).substring(4)}'].join(' | ')} )',
    ].join(' | ')}',
    'withs ::= ${list('with', 6, min: 1)}',
    'with ::= ${object([('field', 'name'), ('value', 'formula')])}',
    if (apps.isNotEmpty) ...[
      'links ::= ${list('link', 2, min: 1)}',
      'link ::= ${object([('app', 'app'), ('direction', 'direction')])}',
      'app ::= ${oneOf(apps)}',
      'direction ::= ${oneOf(const ['send', 'receive'])}',
    ],
    'type ::= ${oneOf(const ['number', 'text', 'yesno', 'date', 'choice'])}',
    'options ::= ${list('label', 12, min: 2)}',
    r'name ::= "\"" [a-z] [a-z0-9_]{0,23} "\""',
    r'maybe-name ::= "\"\"" | name',
    r'label ::= "\"" char{1,30} "\""',
    r'short ::= "\"" char{0,20} "\""',
    r'sentence ::= "\"" char{1,80} "\""',
    r'formula ::= "\"" char{1,160} "\""',
    r'char ::= [^"\\\x00-\x1F]',
    '',
  ].join('\n');
}
