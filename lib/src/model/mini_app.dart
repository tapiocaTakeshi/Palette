/// A mini app's definition is not usable. [problems] says why, one per line.
class MiniAppFormatException implements Exception {
  MiniAppFormatException(this.problems);

  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

/// What a port carries.
enum PortType {
  text('テキスト'),
  number('数値'),
  boolean('オン/オフ'),
  record('ひとまとまりのデータ'),
  list('リスト');

  const PortType(this.label);

  final String label;
}

/// How a port carries it.
enum PortKind {
  /// A value that is kept in sync for as long as the link exists.
  value,

  /// A message sent once, each time something happens.
  event,
}

/// A point at which a mini app can be linked to another one.
class Port {
  const Port({
    required this.name,
    required this.label,
    required this.kind,
    required this.type,
    this.fields = const {},
    this.path,
    this.handler,
  });

  factory Port.fromJson(Map<String, Object?> json) => Port(
    name: json['name']! as String,
    label: json['label'] as String? ?? json['name']! as String,
    kind: PortKind.values.byName(json['kind']! as String),
    type: PortType.values.byName(json['type']! as String),
    fields: {
      for (final entry
          in (json['fields'] as Map<String, Object?>? ?? const {}).entries)
        entry.key: PortType.values.byName(entry.value! as String),
    },
    path: json['path'] as String?,
    handler: json['handler'] as String?,
  );

  final String name;
  final String label;
  final PortKind kind;
  final PortType type;

  /// The fields of a record, or of each item of a list.
  final Map<String, PortType> fields;

  /// Where in the data model a value port reads or writes.
  final String? path;

  /// The handler an event input runs.
  final String? handler;

  Map<String, Object?> toJson() => {
    'name': name,
    'label': label,
    'kind': kind.name,
    'type': type.name,
    if (fields.isNotEmpty)
      'fields': {for (final e in fields.entries) e.key: e.value.name},
    'path': ?path,
    'handler': ?handler,
  };
}

/// Runs [handler] every [seconds] while the app is open and [condition] holds.
class AppTimer {
  const AppTimer({
    required this.seconds,
    required this.handler,
    required this.condition,
  });

  final int seconds;
  final String handler;
  final String condition;
}

/// A saved mini app: an A2UI component tree, its data and its logic.
///
/// Everything in it is data. The logic consists of steps and expressions that
/// `MiniAppRuntime` interprets, so an app keeps working without the model that
/// wrote it.
class MiniApp {
  MiniApp({required this.id, required Map<String, Object?> manifest})
    : manifest = Map.unmodifiable(manifest),
      outputs = _ports(manifest['outputs']),
      inputs = _ports(manifest['inputs']);

  final String id;

  /// The definition as JSON. `validateManifest` has accepted it.
  final Map<String, Object?> manifest;

  final List<Port> outputs;
  final List<Port> inputs;

  String get name => manifest['name']! as String;
  String get description => manifest['description'] as String? ?? '';
  String get icon => manifest['icon'] as String? ?? '';
  String get color => manifest['color'] as String? ?? '';

  List<Map<String, Object?>> get components =>
      (manifest['components']! as List).cast<Map<String, Object?>>();

  Map<String, Object?> get data =>
      manifest['data'] as Map<String, Object?>? ?? const {};

  /// Expressions by the data model path that shows their value.
  Map<String, String> get computed =>
      (manifest['computed'] as Map<String, Object?>? ?? const {})
          .cast<String, String>();

  Map<String, List<Object?>> get handlers =>
      (manifest['handlers'] as Map<String, Object?>? ?? const {})
          .cast<String, List<Object?>>();

  List<AppTimer> get timers => [
    for (final Map<String, Object?> timer
        in (manifest['timers'] as List? ?? const []).cast())
      AppTimer(
        seconds: (timer['every']! as num).toInt(),
        handler: timer['run']! as String,
        condition: timer['while'] as String? ?? 'true',
      ),
  ];

  Port? output(String name) => _find(outputs, name);
  Port? input(String name) => _find(inputs, name);

  MiniApp withManifest(Map<String, Object?> manifest) =>
      MiniApp(id: id, manifest: manifest);

  static List<Port> _ports(Object? json) => [
    for (final Map<String, Object?> port in (json as List? ?? const []).cast())
      Port.fromJson(port),
  ];

  static Port? _find(List<Port> ports, String name) {
    for (final port in ports) {
      if (port.name == name) return port;
    }
    return null;
  }
}
