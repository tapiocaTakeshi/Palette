import 'dart:convert';

import 'package:flutter/services.dart';

import '../runtime/workspace.dart';

/// The sample apps, which also show the model what good apps look like.
class Samples {
  const Samples._(this._apps, this._links);

  final Map<String, Map<String, Object?>> _apps;
  final List<List<String>> _links;

  static Future<Samples> load(AssetBundle bundle) async {
    final json = jsonDecode(
      await bundle.loadString('assets/samples/samples.json'),
    ) as Map<String, Object?>;
    return Samples._((json['apps']! as Map<String, Object?>).cast(), [
      for (final List<Object?> link in (json['links']! as List).cast())
        link.cast(),
    ]);
  }

  List<Map<String, Object?>> get promptExamples => [
    _apps['shopping']!,
    _apps['timer']!,
  ];

  /// Adds every sample to [workspace], linked to each other.
  void addTo(Workspace workspace) {
    final ids = {
      for (final MapEntry(:key, :value) in _apps.entries)
        key: workspace.addApp(value).id,
    };
    for (final [from, output, to, input] in _links) {
      workspace.connect(
        fromApp: ids[from]!,
        output: output,
        toApp: ids[to]!,
        input: input,
      );
    }
  }
}
