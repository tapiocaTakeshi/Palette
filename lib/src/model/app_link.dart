import 'mini_app.dart';

/// A connection from an output of one mini app to an input of another.
class AppLink {
  const AppLink({
    required this.id,
    required this.fromApp,
    required this.output,
    required this.toApp,
    required this.input,
    this.mapping = const {},
  });

  factory AppLink.fromJson(Map<String, Object?> json) => AppLink(
    id: json['id']! as String,
    fromApp: json['fromApp']! as String,
    output: json['output']! as String,
    toApp: json['toApp']! as String,
    input: json['input']! as String,
    mapping: (json['mapping'] as Map<String, Object?>? ?? const {})
        .cast<String, String>(),
  );

  final String id;
  final String fromApp;
  final String output;
  final String toApp;
  final String input;

  /// The source field each field of the input is read from, for records and
  /// lists of records whose field names differ.
  final Map<String, String> mapping;

  Map<String, Object?> toJson() => {
    'id': id,
    'fromApp': fromApp,
    'output': output,
    'toApp': toApp,
    'input': input,
    'mapping': mapping,
  };

  /// Whether the two links connect the same ports.
  bool samePorts(AppLink other) =>
      fromApp == other.fromApp &&
      output == other.output &&
      toApp == other.toApp &&
      input == other.input;

  /// [value] with its fields renamed for the input.
  Object? apply(Object? value) {
    if (mapping.isEmpty) return value;
    return switch (value) {
      final List<Object?> list => list.map(_applyToRecord).toList(),
      _ => _applyToRecord(value),
    };
  }

  Object? _applyToRecord(Object? value) => value is! Map
      ? value
      : {
          for (final MapEntry(key: field, value: source) in mapping.entries)
            field: value[source],
        };
}

/// Whether a value of type [from] can be given to something that takes [to].
bool _fits(PortType from, PortType to) =>
    from == to ||
    (to == PortType.text &&
        (from == PortType.number || from == PortType.boolean));

/// Whether [output] can be linked to [input].
///
/// An event can run a handler or set a value, but a value, which is always
/// there, cannot run a handler.
bool canLink(Port output, Port input) =>
    _fits(output.type, input.type) &&
    (output.kind == PortKind.event || input.kind == PortKind.value) &&
    (input.fields.isEmpty || suggestMapping(output, input) != null);

/// The source field to read each field of [input] from.
///
/// Fields are paired by name, then by type in the order declared. An input
/// field nothing fits is left out, and null is returned if that is all of
/// them.
Map<String, String>? suggestMapping(Port output, Port input) {
  if (input.fields.isEmpty) return const {};
  final free = Map.of(output.fields);
  final mapping = <String, String>{};
  for (final MapEntry(key: field, value: type) in input.fields.entries) {
    final sameName = free[field];
    if (sameName != null && _fits(sameName, type)) {
      mapping[field] = field;
      free.remove(field);
    }
  }
  for (final MapEntry(key: field, value: type) in input.fields.entries) {
    if (mapping.containsKey(field)) continue;
    // An exact type first, so that a number is not spent on a text field.
    final source =
        free.keys.where((name) => free[name] == type).firstOrNull ??
        free.keys.where((name) => _fits(free[name]!, type)).firstOrNull;
    if (source != null) {
      mapping[field] = source;
      free.remove(source);
    }
  }
  return mapping.isEmpty ? null : mapping;
}

/// The fields of [output] that [inputField] of [input] can be read from.
List<String> sourcesFor(Port output, Port input, String inputField) => [
  for (final entry in output.fields.entries)
    if (_fits(entry.value, input.fields[inputField]!)) entry.key,
];
