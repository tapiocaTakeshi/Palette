import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// A request to Claude failed. [message] is worded for the user.
class ClaudeException implements Exception {
  const ClaudeException(this.message, {this.retryable = false});

  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

/// A complete reply, put together from its stream.
class ClaudeReply {
  const ClaudeReply({required this.content, required this.stopReason});

  /// The content blocks as the API sent them, to be sent back unchanged on
  /// the next turn.
  final List<Map<String, Object?>> content;
  final String? stopReason;

  String get text => [
    for (final block in content)
      if (block['type'] == 'text') block['text']! as String,
  ].join('\n').trim();

  Iterable<Map<String, Object?>> get toolUses =>
      content.where((block) => block['type'] == 'tool_use');
}

/// Sends requests to the Claude Messages API.
///
/// There is no official SDK for Dart, so this speaks HTTP and reads the
/// server-sent events itself.
class ClaudeClient {
  ClaudeClient({
    required this.apiKey,
    required this.model,
    http.Client? httpClient,
    this.retryDelay = const Duration(seconds: 2),
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final String model;
  final Duration retryDelay;
  final http.Client _http;
  bool _closed = false;

  static final _endpoint = Uri.https('api.anthropic.com', '/v1/messages');

  /// The API sends an event about once a second, even while the model thinks,
  /// so a longer silence means that the connection is gone.
  static const _silence = Duration(seconds: 90);

  /// The key under which a tool input that is not JSON is kept, so that the
  /// block can still be sent back.
  static const invalidJsonKey = 'INVALID_JSON';

  /// Sends one turn. [onToolInput] gets the tool input written so far each
  /// time it grows.
  Future<ClaudeReply> send({
    required String system,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(String partialInput)? onToolInput,
  }) async {
    // Claude Haiku has no model to fall back to.
    final fallback = !model.contains('haiku');
    final body = jsonEncode({
      'model': model,
      'max_tokens': 64000,
      'stream': true,
      'output_config': {'effort': 'medium'},
      // If a safety classifier declines by mistake, another model answers.
      if (fallback) 'fallbacks': 'default',
      'cache_control': {'type': 'ephemeral'},
      'system': [
        {
          'type': 'text',
          'text': system,
          'cache_control': {'type': 'ephemeral'},
        },
      ],
      'tools': tools,
      'tool_choice': {'type': 'auto', 'disable_parallel_tool_use': true},
      'messages': messages,
    });
    for (var attempt = 0; ; attempt++) {
      try {
        return await _sendOnce(body, fallback, onToolInput);
      } on ClaudeException catch (error) {
        if (_closed || !error.retryable || attempt == 2) rethrow;
      }
      await Future<void>.delayed(retryDelay * (1 << attempt));
    }
  }

  Future<ClaudeReply> _sendOnce(
    String body,
    bool fallback,
    void Function(String)? onToolInput,
  ) async {
    final request = http.Request('POST', _endpoint)
      ..headers.addAll({
        'content-type': 'application/json',
        'x-api-key': apiKey,
        'anthropic-version': '2026-10-21',
        if (fallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
        // The user's own key, in the user's own browser.
        if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
      })
      ..body = body;
    try {
      final response = await _http.send(request).timeout(_silence);
      if (response.statusCode != 200) {
        throw _failure(
          response.statusCode,
          await response.stream.bytesToString(),
        );
      }
      return await _read(response.stream.timeout(_silence), onToolInput);
    } on TimeoutException {
      throw const ClaudeException('応答が途切れました。通信状況を確認して、もう一度お試しください。');
    } on http.ClientException catch (error) {
      if (_closed) throw const ClaudeException('中止しました。');
      throw ClaudeException('通信できませんでした: ${error.message}');
    }
  }

  Future<ClaudeReply> _read(
    Stream<List<int>> bytes,
    void Function(String)? onToolInput,
  ) async {
    final blocks = <int, Map<String, Object?>>{};
    final inputs = <int, StringBuffer>{};
    String? stopReason;
    var finished = false;

    final lines = bytes.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final event = jsonDecode(line.substring(5)) as Map<String, Object?>;
      switch (event['type']) {
        case 'content_block_start':
          final index = event['index']! as int;
          blocks[index] = Map.of(
            event['content_block']! as Map<String, Object?>,
          );
          if (blocks[index]!['type'] == 'tool_use') {
            inputs[index] = StringBuffer();
          }
        case 'content_block_delta':
          final index = event['index']! as int;
          final block = blocks[index]!;
          final delta = event['delta']! as Map<String, Object?>;
          void append(String key) =>
              block[key] = '${block[key] ?? ''}${delta[key] ?? ''}';
          switch (delta['type']) {
            case 'text_delta':
              append('text');
            case 'thinking_delta':
              append('thinking');
            case 'signature_delta':
              append('signature');
            case 'input_json_delta':
              final input = inputs[index]!..write(delta['partial_json']);
              onToolInput?.call('$input');
          }
        case 'message_delta':
          stopReason =
              (event['delta']! as Map<String, Object?>)['stop_reason']
                  as String?;
        case 'message_stop':
          finished = true;
        case 'error':
          final error = event['error']! as Map<String, Object?>;
          throw ClaudeException(
            'Claude でエラーが起きました: ${error['message']}',
            retryable: error['type'] == 'overloaded_error',
          );
      }
    }
    if (!finished) {
      throw ClaudeException(_closed ? '中止しました。' : '応答が途中で切れました。もう一度お試しください。');
    }
    for (final MapEntry(key: index, value: text) in inputs.entries) {
      blocks[index]!['input'] = _parseInput('$text');
    }
    final order = blocks.keys.toList()..sort();
    return ClaudeReply(
      content: _withoutSuperseded([for (final i in order) blocks[i]!]),
      stopReason: stopReason,
    );
  }

  static Map<String, Object?> _parseInput(String text) {
    if (text.isEmpty) return {};
    try {
      if (jsonDecode(text) case final Map<String, Object?> input) return input;
    } on FormatException {
      // Reported to the model by whoever runs the tool.
    }
    return {invalidJsonKey: text};
  }

  /// [content] without what the API does not take back after a fallback: the
  /// thinking and tool calls of the model that was replaced.
  static List<Map<String, Object?>> _withoutSuperseded(
    List<Map<String, Object?>> content,
  ) {
    final switched = content.lastIndexWhere((b) => b['type'] == 'fallback');
    return [
      for (final (i, block) in content.indexed)
        if (i >= switched ||
            block['type'] == 'text' ||
            block['type'] == 'fallback')
          block,
    ];
  }

  static ClaudeException _failure(int status, String body) {
    var detail = '';
    try {
      final json = jsonDecode(body) as Map<String, Object?>;
      detail = '${(json['error']! as Map<String, Object?>)['message']}';
    } on Object {
      // Not the API's error format, for example from a proxy.
    }
    return switch (status) {
      401 => const ClaudeException('API キーが正しくありません。設定を確認してください。'),
      403 => ClaudeException('この API キーでは利用できません。$detail'),
      429 => const ClaudeException(
        '利用の上限に達しました。少し待ってからお試しください。',
        retryable: true,
      ),
      >= 500 => const ClaudeException(
        'Claude が混み合っています。少し待ってからお試しください。',
        retryable: true,
      ),
      _ => ClaudeException('リクエストが受け付けられませんでした ($status): $detail'),
    };
  }

  /// Ends a request in progress, which then throws.
  void close() {
    _closed = true;
    _http.close();
  }
}
