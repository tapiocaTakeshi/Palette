import 'dart:convert';

import '../model/app_link.dart';
import '../model/mini_app.dart';
import '../runtime/manifest_validator.dart';
import 'builder_prompt.dart';
import 'claude_client.dart';

/// A link the model proposes. A null app is the one being built.
typedef ProposedLink = ({
  String? fromApp,
  String output,
  String? toApp,
  String input,
});

/// What came of a request to the builder.
sealed class BuildResult {
  const BuildResult(this.comment);

  /// What the model wrote to the user.
  final String comment;
}

/// The model only answered, for example with a question.
class BuildAnswer extends BuildResult {
  const BuildAnswer(super.comment);
}

class BuiltApp extends BuildResult {
  const BuiltApp(super.comment, {required this.manifest, required this.links});

  /// The app's definition, which has passed `validateManifest`.
  final Map<String, Object?> manifest;
  final List<ProposedLink> links;
}

class BuildProgress {
  const BuildProgress({this.name, this.components = 0, this.fixing = false});

  final String? name;
  final int components;

  /// Whether the model is correcting a definition that did not pass.
  final bool fixing;
}

/// A conversation with Claude in which one mini app takes shape.
class AppBuilder {
  /// [editing] is the app to change, or null to make a new one. [others] are
  /// the apps it could be linked to.
  AppBuilder({
    required this._client,
    required this._systemPrompt,
    required this._others,
    this._editing,
  });

  final ClaudeClient _client;
  final String _systemPrompt;
  final List<MiniApp> _others;
  final MiniApp? _editing;

  /// The conversation as the API sees it. It only ever grows at the end,
  /// since the API rejects a history whose earlier part has changed. The
  /// turns of a failed request are taken back off the end.
  final List<Map<String, Object?>> _messages = [];

  /// Answers to the tool calls of the last reply, sent with the next turn.
  List<Map<String, Object?>> _toolResults = [];

  static const int _maxAttempts = 4;
  static final _componentKey = RegExp(r'"component"\s*:');
  static final _nameKey = RegExp(r'"name"\s*:\s*"((?:[^"\\]|\\.)*)"');

  Future<BuildResult> request(
    String text, {
    void Function(BuildProgress progress)? onProgress,
  }) async {
    final length = _messages.length;
    final results = _toolResults;
    try {
      return await _request(text, onProgress);
    } on Object {
      _messages.length = length;
      _toolResults = results;
      rethrow;
    }
  }

  Future<BuildResult> _request(
    String text,
    void Function(BuildProgress)? onProgress,
  ) async {
    final first = _messages.isEmpty;
    _messages.add({
      'role': 'user',
      'content': [
        ..._toolResults,
        if (first) {'type': 'text', 'text': _context()},
        {'type': 'text', 'text': text},
      ],
    });
    _toolResults = [];

    List<String> problems = const [];
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      onProgress?.call(BuildProgress(fixing: attempt > 0));
      final reply = await _client.send(
        system: _systemPrompt,
        messages: _messages,
        tools: [saveTool],
        onToolInput: (input) => onProgress?.call(
          BuildProgress(
            name: _nameKey.firstMatch(input)?[1],
            components: _componentKey.allMatches(input).length,
            fixing: attempt > 0,
          ),
        ),
      );
      switch (reply.stopReason) {
        case 'tool_use' || 'end_turn':
          break;
        case 'refusal':
          throw const ClaudeException('この内容のアプリは作れませんでした。別の言い方でお試しください。');
        case 'max_tokens':
          throw const ClaudeException('アプリが大きくなりすぎました。機能を絞ってお試しください。');
        default:
          throw ClaudeException('応答を最後まで受け取れませんでした (${reply.stopReason})。');
      }
      _messages.add({'role': 'assistant', 'content': reply.content});

      final calls = reply.toolUses.toList();
      if (calls.isEmpty) {
        if (reply.text.isEmpty) {
          throw const ClaudeException('応答が空でした。もう一度お試しください。');
        }
        return BuildAnswer(reply.text);
      }
      try {
        final app = await _accept(calls.last, reply.text);
        _toolResults = [
          for (final call in calls) _result(call, 'Shown to the user.'),
        ];
        return app;
      } on MiniAppFormatException catch (error) {
        problems = error.problems;
        _messages.add({
          'role': 'user',
          'content': [
            for (final call in calls)
              _result(
                call,
                'Not accepted. Correct these problems and call '
                '$saveToolName again with the whole app:\n'
                '${problems.take(30).map((p) => '- $p').join('\n')}',
                isError: true,
              ),
          ],
        });
      }
    }
    throw ClaudeException(
      'うまく組み立てられませんでした。内容を少し変えてお試しください。\n${problems.take(3).join('\n')}',
    );
  }

  static Map<String, Object?> _result(
    Map<String, Object?> call,
    String content, {
    bool isError = false,
  }) => {
    'type': 'tool_result',
    'tool_use_id': call['id'],
    'content': content,
    if (isError) 'is_error': true,
  };

  String _context() {
    final editing = _editing;
    final others = [
      for (final app in _others)
        {
          'id': app.id,
          'name': app.name,
          'description': app.description,
          'outputs': [for (final port in app.outputs) _describe(port)],
          'inputs': [for (final port in app.inputs) _describe(port)],
        },
    ];
    return [
      'The user\'s ${editing == null ? '' : 'other '}existing apps: '
          '${jsonEncode(others)}',
      if (editing != null) ...[
        'The user wants to change this app. Keep everything they do not ask '
            'to change, including data paths and port names, since their saved '
            'data and links depend on them:',
        jsonEncode(editing.manifest),
      ],
    ].join('\n\n');
  }

  static Map<String, Object?> _describe(Port port) =>
      port.toJson()..removeWhere((key, _) => key == 'path' || key == 'handler');

  Future<BuiltApp> _accept(Map<String, Object?> call, String comment) async {
    final input = call['input']! as Map<String, Object?>;
    if (call['name'] != saveToolName) {
      throw MiniAppFormatException(['${call['name']} というツールはありません']);
    }
    if (input.containsKey(ClaudeClient.invalidJsonKey)) {
      throw MiniAppFormatException(['The input was not valid JSON.']);
    }
    final manifest = await validateManifest(input);
    return BuiltApp(
      comment,
      manifest: manifest,
      links: _links(input['links'], MiniApp(id: 'self', manifest: manifest)),
    );
  }

  List<ProposedLink> _links(Object? json, MiniApp self) {
    if (json == null) return const [];
    if (json is! List) throw MiniAppFormatException(['links: リストにしてください']);
    final apps = {for (final app in _others) app.id: app, 'self': self};
    final links = <ProposedLink>[];
    final problems = <String>[];
    for (final (i, item) in json.indexed) {
      if (item
          case {
            'from': final String from,
            'output': final String output,
            'to': final String to,
            'input': final String input,
          }
          when (from == 'self') != (to == 'self')) {
        final source = apps[from]?.output(output);
        final target = apps[to]?.input(input);
        if (source == null || target == null) {
          problems.add('links[$i]: アプリまたはポートが見つかりません');
        } else if (!canLink(source, target)) {
          problems.add('links[$i]: 出力と入力の種類が合いません');
        } else {
          links.add((
            fromApp: from == 'self' ? null : from,
            output: output,
            toApp: to == 'self' ? null : to,
            input: input,
          ));
        }
      } else {
        problems.add('links[$i]: from と to のどちらか一方だけを "self" にしてください');
      }
    }
    if (problems.isNotEmpty) throw MiniAppFormatException(problems);
    return links;
  }

  void dispose() => _client.close();
}
