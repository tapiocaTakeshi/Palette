import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../genui/app_builder.dart';
import '../genui/blueprint_prompt.dart';
import 'cloud_provider.dart';

/// A service could not be used. [message] is worded for the user.
class CloudException extends BuildException {
  const CloudException(super.message, {this.passing = false});

  /// Whether it may work when asked again.
  final bool passing;
}

Map<String, String> _headers(CloudAccount account) => {
  'content-type': 'application/json',
  ...switch (account.provider.protocol) {
    CloudProtocol.anthropic => {
      'x-api-key': account.apiKey,
      'anthropic-version': '2026-10-21',
      // The user's own key, in the user's own browser.
      if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
    },
    CloudProtocol.openAi => {
      if (account.apiKey.isNotEmpty)
        'authorization': 'Bearer ${account.apiKey}',
    },
  },
};

/// The text in [body] that says what went wrong, in whichever of the shapes
/// the services use.
String _detail(String body) {
  Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return '';
  }
  if (json is List && json.isNotEmpty) json = json.first;
  return switch (json) {
    {'error': {'message': final String message}} => message,
    {'error': final String message} => message,
    {'message': final String message} => message,
    {'detail': final String message} => message,
    _ => '',
  };
}

CloudException _failure(CloudAccount account, int status, String body) {
  final name = account.provider.label;
  final detail = _detail(body);
  return switch (status) {
    401 => CloudException('$name の API キーが正しくありません。設定を確かめてください。'),
    402 => CloudException('$name の残高が足りません。$detail'),
    429 => CloudException(
      '$name の利用上限に達しました。少し待つか、プランを確かめてください。$detail',
      passing: true,
    ),
    >= 500 => CloudException('$name が混み合っています。少し待ってからお試しください。', passing: true),
    _ => CloudException('$name に断られました（$status）。$detail'),
  };
}

/// The models the key in [account] can use to write text, newest first where
/// the service tells.
Future<List<String>> listCloudModels(
  CloudAccount account, [
  http.Client? client,
]) async {
  final http_ = client ?? http.Client();
  try {
    final url = account.url('models');
    final response = await http_
        .get(
          account.provider.protocol == CloudProtocol.anthropic
              ? url.replace(queryParameters: {'limit': '1000'})
              : url,
          headers: _headers(account),
        )
        .timeout(const Duration(seconds: 20));
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode != 200) {
      throw _failure(account, response.statusCode, body);
    }
    final json = jsonDecode(body);
    final models = <(String, num)>[
      for (final item in switch (json) {
        final List<Object?> models => models,
        {'data': final List<Object?> models} => models,
        _ => const <Object?>[],
      })
        if (item case {'id': final String id} when _writes(id, item))
          (
            id.replaceFirst(RegExp('^models/'), ''),
            switch (item['created']) {
              final num created => created,
              _ => 0,
            },
          ),
    ];
    // Dart's sort does not keep the order of equals, and Anthropic's list has
    // no "created" but is in order already.
    if (models.any((m) => m.$2 != 0)) {
      models.sort((a, b) {
        final newer = b.$2.compareTo(a.$2);
        return newer != 0 ? newer : a.$1.compareTo(b.$1);
      });
    }
    return [for (final (id, _) in models) id];
  } on TimeoutException {
    throw const CloudException('応答がありませんでした。通信を確かめてください。');
  } on http.ClientException {
    throw const CloudException('つながりませんでした。通信と接続先を確かめてください。');
  } on FormatException {
    throw const CloudException('モデルの一覧を読めませんでした。接続先を確かめてください。');
  } finally {
    if (client == null) http_.close();
  }
}

final _otherPurpose = RegExp(
  'embed|tts|whisper|transcri|dall-e|image|audio|realtime|moderation|'
  'speech|sora|veo|video|guard|rerank|ocr|imagen|lyria|aqa|babbage|davinci',
);

bool _writes(String id, Map<Object?, Object?> item) =>
    switch (item['architecture']) {
      {'output_modalities': final List<Object?> output} => output.contains(
        'text',
      ),
      _ => !_otherPurpose.hasMatch(id.toLowerCase()),
    };

/// Has a service write the reply.
class CloudGenerator implements TextGenerator {
  CloudGenerator(
    this._account, {
    this._createClient = http.Client.new,
    this._pause = const Duration(seconds: 2),
  });

  /// The account to use, asked for anew each time.
  final CloudAccount? Function() _account;
  final http.Client Function() _createClient;
  final Duration _pause;

  http.Client? _client;
  bool _stopped = false;

  /// Models think before they write, and not every service sends signs of
  /// life in the meantime.
  static const _silence = Duration(minutes: 3);

  /// The Claude models for which another one can answer if a safety
  /// classifier declines by mistake.
  static final _fallback = RegExp(
    r'^claude-(fable-5-[12]|opus-5(-[56])?|sonnet-5-[56])$',
  );

  @override
  Stream<String> generate({
    required String system,
    required String prompt,
    required String grammar,
    int attempt = 0,
  }) async* {
    final account = _account()!;
    _stopped = false;
    for (var tries = 0; ; tries++) {
      final client = _client = _createClient();
      var written = false;
      try {
        // There is no grammar here, so the model is told the form.
        final text = _send(client, account, '$system\n$blueprintForm', prompt);
        await for (final piece in text) {
          written = true;
          yield piece;
        }
        return;
      } on CloudException catch (error) {
        if (_stopped) return;
        if (!error.passing || written || tries == 2) rethrow;
      } on TimeoutException {
        if (_stopped) return;
        throw const CloudException('応答が途切れました。通信を確かめて、もう一度お試しください。');
      } on http.ClientException {
        if (_stopped) return;
        throw const CloudException('つながりませんでした。通信を確かめて、もう一度お試しください。');
      } on FormatException {
        throw const CloudException('応答を読めませんでした。設定の接続先を確かめてください。');
      } finally {
        client.close();
      }
      await Future<void>.delayed(_pause * (1 << tries));
      if (_stopped) return;
    }
  }

  Stream<String> _send(
    http.Client client,
    CloudAccount account,
    String system,
    String prompt,
  ) async* {
    final anthropic = account.provider.protocol == CloudProtocol.anthropic;
    final fallback = anthropic && _fallback.hasMatch(account.model);
    final request =
        http.Request(
            'POST',
            account.url(anthropic ? 'messages' : 'chat/completions'),
          )
          ..headers.addAll({
            ..._headers(account),
            if (fallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
          })
          ..body = jsonEncode({
            'model': account.model,
            'stream': true,
            if (anthropic) ...{
              'max_tokens': 16000,
              if (fallback) 'fallbacks': 'default',
              'system': [
                {
                  'type': 'text',
                  'text': system,
                  'cache_control': {'type': 'ephemeral'},
                },
              ],
            },
            'messages': [
              if (!anthropic) {'role': 'system', 'content': system},
              {'role': 'user', 'content': prompt},
            ],
          });
    final response = await client.send(request).timeout(_silence);
    if (response.statusCode != 200) {
      final body = await response.stream.toBytes().timeout(_silence);
      throw _failure(
        account,
        response.statusCode,
        utf8.decode(body, allowMalformed: true),
      );
    }
    final lines = response.stream
        .timeout(_silence)
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      switch (jsonDecode(data)) {
        // Anthropic.
        case {
          'type': 'content_block_delta',
          'delta': {'type': 'text_delta', 'text': final String text},
        }:
          yield text;
        case {'type': 'message_delta', 'delta': {'stop_reason': 'refusal'}}:
          throw const CloudException('この依頼は AI に断られました。言い方を変えてお試しください。');
        // Everyone else.
        case {'choices': [{'delta': {'content': final String text}}, ...]}:
          yield text;
        case {'error': final Object error}:
          throw CloudException(
            '${account.provider.label} でエラーが起きました。'
            '${_detail(jsonEncode({'error': error}))}',
            passing: true,
          );
      }
    }
  }

  @override
  void stop() {
    _stopped = true;
    _client?.close();
  }

  @override
  Future<void> release() async {}
}

/// Passes each request on to the service the user chose, or to the model on
/// the device if there is none.
class ChosenGenerator implements TextGenerator {
  ChosenGenerator({
    required this._useCloud,
    required this._cloud,
    required this._local,
  });

  final bool Function() _useCloud;
  final TextGenerator _cloud;
  final TextGenerator _local;

  @override
  Stream<String> generate({
    required String system,
    required String prompt,
    required String grammar,
    int attempt = 0,
  }) => (_useCloud() ? _cloud : _local).generate(
    system: system,
    prompt: prompt,
    grammar: grammar,
    attempt: attempt,
  );

  @override
  void stop() {
    _cloud.stop();
    _local.stop();
  }

  @override
  Future<void> release() => _local.release();
}
