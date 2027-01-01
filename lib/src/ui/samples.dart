import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../genui/blueprint.dart';
import '../runtime/workspace.dart';

/// The sample apps, which also show the model what good blueprints look like.
class Samples {
  Samples.fromJson(this._json);

  final Map<String, Object?> _json;

  static Future<Samples> load(AssetBundle bundle) async => Samples.fromJson(
    jsonDecode(await bundle.loadString('assets/samples/samples.json'))
        as Map<String, Object?>,
  );

  Map<String, Object?> _app(Object? name) =>
      (_json['apps']! as Map<String, Object?>)[name]! as Map<String, Object?>;

  /// Requests with the blueprints that answer them.
  List<Map<String, Object?>> get promptExamples => [
    for (final name in _json['examples']! as List<Object?>) _app(name),
  ];

  /// The definitions of the sample apps by name, with a few records in them.
  Map<String, Map<String, Object?>> manifests() {
    final now = DateTime.now();
    final today = [
      '${now.year}',
      '${now.month}'.padLeft(2, '0'),
      '${now.day}'.padLeft(2, '0'),
    ].join('-');
    return {
      for (final name in (_json['samples']! as List<Object?>).cast<String>())
        name: () {
          final app = _app(name);
          final manifest = compileBlueprint(
            app['blueprint']! as Map<String, Object?>,
          ).manifest;
          final data = manifest['data']! as Map<String, Object?>;
          if (app['records'] case final Map<String, Object?> lists) {
            for (final MapEntry(key: list, value: records) in lists.entries) {
              data[list] = [
                for (final record in records! as List<Object?>)
                  {
                    'id': const Uuid().v4(),
                    'date': today,
                    ...record! as Map<String, Object?>,
                  },
              ];
            }
          }
          return manifest;
        }(),
    };
  }

  /// Output and input of each link, with the names of their apps.
  List<List<String>> get links => [
    for (final link in _json['links']! as List<Object?>)
      (link! as List<Object?>).cast(),
  ];

  /// Adds every sample to [workspace], linked to each other.
  void addTo(Workspace workspace) {
    final ids = {
      for (final MapEntry(:key, :value) in manifests().entries)
        key: workspace.addApp(value).id,
    };
    for (final [from, output, to, input] in links) {
      workspace.connect(
        fromApp: ids[from]!,
        output: output,
        toApp: ids[to]!,
        input: input,
      );
    }
  }
}
