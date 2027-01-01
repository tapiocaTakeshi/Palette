import 'dart:convert';

import '../model/mini_app.dart';
import '../runtime/manifest_validator.dart';
import 'blueprint.dart';
import 'blueprint_prompt.dart';

/// A model that writes blueprints.
abstract interface class TextGenerator {
  /// Streams the reply to [prompt] in pieces, which together fit [grammar] if
  /// the model can be held to one. [attempt] counts up when the
  /// same thing is asked again, so that the reply can differ.
  Stream<String> generate({
    required String system,
    required String prompt,
    required String grammar,
    int attempt = 0,
  });

  /// Ends the reply in progress, whose stream then closes.
  void stop();

  /// Frees what [generate] holds on to for the next time.
  Future<void> release();
}

/// The app could not be built. [message] is worded for the user.
class BuildException implements Exception {
  const BuildException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A link the user asked for. A null app is the one being built.
typedef ProposedLink = ({
  String? fromApp,
  String output,
  String? toApp,
  String input,
});

class BuiltApp {
  const BuiltApp({required this.manifest, required this.links});

  /// The app's definition, which has passed `validateManifest`.
  final Map<String, Object?> manifest;
  final List<ProposedLink> links;
}

class BuildProgress {
  const BuildProgress({this.name, this.blocks = 0, this.fixing = false});

  final String? name;
  final int blocks;

  /// Whether the model is correcting a blueprint that did not make sense.
  final bool fixing;
}

/// Builds one mini app, and changes it as the user asks.
///
/// The model writes a blueprint, if possible kept in form by a grammar. What a
/// grammar cannot rule out, such as a name that was never declared, goes back
/// to the model once. After that whatever makes sense is used.
class AppBuilder {
  /// [editing] is the app to change, or null to make a new one. [others] are
  /// the apps it could be linked to.
  AppBuilder({
    required this._generator,
    required this._systemPrompt,
    required this._others,
    MiniApp? editing,
  }) : _blueprint = editing?.manifest['blueprint'] as Map<String, Object?>?;

  final TextGenerator _generator;
  final String _systemPrompt;
  final List<MiniApp> _others;

  /// The app as it is now.
  Map<String, Object?>? _blueprint;
  bool _stopped = false;

  static const int _attempts = 2;
  static final _blockKey = RegExp('"block":');
  static final _nameKey = RegExp('"name":"([^"]*)"');
  static final _linkWords = RegExp('連携|つな|繋|リンク|送|link|connect');

  Future<BuiltApp> request(
    String text, {
    void Function(BuildProgress progress)? onProgress,
  }) async {
    final apps = _mentioned(text);
    final grammar = blueprintGrammar(apps: [for (final app in apps) app.name]);
    final ask = blueprintRequest(
      text,
      current: _blueprint,
      apps: [for (final app in apps) app.name],
    );

    var prompt = ask;
    BuiltApp? best;
    var fewest = 0;
    for (var attempt = 0; attempt < _attempts; attempt++) {
      final fixing = attempt > 0;
      onProgress?.call(BuildProgress(fixing: fixing));
      final reply = StringBuffer();
      await for (final piece in _generator.generate(
        system: _systemPrompt,
        prompt: prompt,
        grammar: grammar,
        attempt: attempt,
      )) {
        if (_stopped) break;
        reply.write(piece);
        final written = '$reply';
        onProgress?.call(
          BuildProgress(
            name: _nameKey.firstMatch(written)?[1],
            blocks: _blockKey.allMatches(written).length,
            fixing: fixing,
          ),
        );
      }
      if (_stopped) throw const BuildException('中止しました。');

      final json = _parse('$reply');
      // Cut off: the model ran out of room, most likely by repeating itself.
      if (json == null) continue;
      final links = json.remove('links');
      final compiled = compileBlueprint(json);
      try {
        final manifest = await validateManifest(compiled.manifest);
        final built = BuiltApp(
          manifest: manifest,
          links: _links(links, apps, MiniApp(id: 'self', manifest: manifest)),
        );
        if (compiled.problems.isEmpty) return _accept(built);
        if (best == null || compiled.problems.length < fewest) {
          best = built;
          fewest = compiled.problems.length;
        }
      } on MiniAppFormatException {
        // The model sees what it got wrong in the blueprint, not in the
        // definition made from it, which it has never seen.
      }
      prompt =
          '$ask\n\nYour first try had these mistakes. Write the whole '
          'blueprint again without them:\n'
          '${compiled.problems.take(8).map((p) => '- $p').join('\n')}\n\n'
          'First try:\n${jsonEncode(json)}';
    }
    if (best != null) return _accept(best);
    throw const BuildException('うまく組み立てられませんでした。言い方を変えるか、機能を絞ってお試しください。');
  }

  static final _thoughts = RegExp('<think>.*?</think>', dotAll: true);

  /// The JSON in [reply], which a model without a grammar may have put
  /// between other text.
  static Map<String, Object?>? _parse(String reply) {
    final text = reply.replaceAll(_thoughts, '');
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end < start) return null;
    try {
      final json = jsonDecode(text.substring(start, end + 1));
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  BuiltApp _accept(BuiltApp built) {
    _blueprint = built.manifest['blueprint']! as Map<String, Object?>;
    return built;
  }

  /// The apps [text] asks to link to. A small model links whatever it is
  /// told about, so it only hears of apps when the user brings them up.
  List<MiniApp> _mentioned(String text) {
    final named = <String, MiniApp>{
      for (final app in _others)
        if (text.contains(app.name)) app.name: app,
    };
    if (named.isNotEmpty || !_linkWords.hasMatch(text)) {
      return named.values.toList();
    }
    return {for (final app in _others) app.name: app}.values.take(12).toList();
  }

  static List<ProposedLink> _links(
    Object? json,
    List<MiniApp> apps,
    MiniApp self,
  ) {
    final links = <ProposedLink>{};
    for (final item in json is List ? json : const []) {
      if (item is! Map) continue;
      final other = apps.where((app) => app.name == item['app']).firstOrNull;
      if (other == null) continue;
      ProposedLink? sending() => switch (portsToConnect(self, other)) {
        final ports? => (
          fromApp: null,
          output: ports.output.name,
          toApp: other.id,
          input: ports.input.name,
        ),
        null => null,
      };
      ProposedLink? receiving() => switch (portsToConnect(other, self)) {
        final ports? => (
          fromApp: other.id,
          output: ports.output.name,
          toApp: null,
          input: ports.input.name,
        ),
        null => null,
      };
      // The other way round is better than no link at all.
      final link = item['direction'] == 'receive'
          ? receiving() ?? sending()
          : sending() ?? receiving();
      if (link != null) links.add(link);
    }
    return links.toList();
  }

  /// Ends a request in progress, which then throws.
  void dispose() {
    _stopped = true;
    _generator.stop();
  }
}
