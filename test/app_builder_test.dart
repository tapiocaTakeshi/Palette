import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palette/src/genui/app_builder.dart';
import 'package:palette/src/genui/claude_client.dart';
import 'package:palette/src/model/mini_app.dart';

import 'workspace_test.dart' show counter;

/// The stream of a reply, with its text cut into small pieces.
String sse(List<Map<String, Object?>> blocks, String stopReason) {
  final out = StringBuffer();
  void event(Map<String, Object?> data) =>
      out.write('event: ${data['type']}\ndata: ${jsonEncode(data)}\n\n');
  event({'type': 'message_start', 'message': <String, Object?>{}});
  for (final (index, block) in blocks.indexed) {
    void delta(Map<String, Object?> delta) =>
        event({'type': 'content_block_delta', 'index': index, 'delta': delta});
    event({
      'type': 'content_block_start',
      'index': index,
      'content_block': switch (block['type']) {
        'tool_use' => {...block, 'input': <String, Object?>{}},
        'text' => {'type': 'text', 'text': ''},
        'thinking' => {'type': 'thinking', 'thinking': '', 'signature': ''},
        _ => block,
      },
    });
    switch (block['type']) {
      case 'text':
        delta({'type': 'text_delta', 'text': block['text']});
      case 'thinking':
        delta({'type': 'signature_delta', 'signature': block['signature']});
      case 'tool_use':
        final json = block['input'] is String
            ? block['input']! as String
            : jsonEncode(block['input']);
        for (var i = 0; i < json.length; i += 50) {
          final end = i + 50 < json.length ? i + 50 : json.length;
          delta({
            'type': 'input_json_delta',
            'partial_json': json.substring(i, end),
          });
        }
    }
    event({'type': 'content_block_stop', 'index': index});
  }
  event({
    'type': 'message_delta',
    'delta': {'stop_reason': stopReason},
  });
  event({'type': 'message_stop'});
  return '$out';
}

Map<String, Object?> call(Object input, [String id = 'toolu_1']) => {
  'type': 'tool_use',
  'id': id,
  'name': 'save_mini_app',
  'input': input,
};

void main() {
  late List<Map<String, Object?>> requests;

  AppBuilder builder(
    List<http.Response Function()> replies, {
    List<MiniApp> others = const [],
  }) {
    requests = [];
    final queue = replies.iterator;
    return AppBuilder(
      client: ClaudeClient(
        apiKey: 'test',
        model: 'claude-opus-5-6',
        retryDelay: Duration.zero,
        httpClient: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map<String, Object?>);
          queue.moveNext();
          return queue.current();
        }),
      ),
      systemPrompt: 'system',
      others: others,
    );
  }

  http.Response Function() ok(
    List<Map<String, Object?>> blocks, [
    String stopReason = 'tool_use',
  ]) =>
      () => http.Response.bytes(utf8.encode(sse(blocks, stopReason)), 200);

  List<Object?> lastContent(int request) =>
      ((requests[request]['messages']! as List).last as Map)['content'] as List;

  test('builds an app with a proposed link and reports progress', () async {
    final other = MiniApp(id: 'other', manifest: counter());
    final progress = <BuildProgress>[];
    final result = await builder(
      [
        ok([
          {'type': 'text', 'text': 'できました。'},
          call({
            ...counter(),
            'links': [
              {'from': 'self', 'output': 'n', 'to': 'other', 'input': 'seen'},
            ],
          }),
        ]),
      ],
      others: [other],
    ).request('カウンター', onProgress: progress.add);

    final app = result as BuiltApp;
    expect(app.comment, 'できました。');
    expect(app.manifest, isNot(contains('links')));
    expect(app.links.single.toApp, 'other');
    expect(progress.last.name, 'カウンター');
    expect(progress.last.components, 3);
    expect(jsonEncode(requests.single['messages']), contains('相手の回数'));
  });

  test(
    'sends problems back, with the reply unchanged, until it is right',
    () async {
      final thinking = {
        'type': 'thinking',
        'thinking': '',
        'signature': 'sig-1',
      };
      final subject = builder([
        ok([
          thinking,
          call(counter({'name': ''})),
        ]),
        ok([call('{"name": "broken', 'toolu_2')]),
        ok([call(counter(), 'toolu_3')]),
        ok([
          {'type': 'text', 'text': 'どういたしまして。'},
        ], 'end_turn'),
      ]);
      expect(await subject.request('カウンター'), isA<BuiltApp>());
      expect(requests, hasLength(3));
      final history = requests[1]['messages']! as List;
      expect(((history[1] as Map)['content'] as List).first, thinking);
      expect(
        lastContent(1).single,
        allOf(
          containsPair('is_error', true),
          containsPair('tool_use_id', 'toolu_1'),
          containsPair('content', contains('name')),
        ),
      );

      // The accepted call is answered along with the next request, and the
      // history before it is the same as ever.
      final answer = await subject.request('ありがとう');
      expect(answer.comment, 'どういたしまして。');
      expect(lastContent(3).first, containsPair('tool_use_id', 'toolu_3'));
      final before = requests[2]['messages']! as List;
      final after = requests[3]['messages']! as List;
      expect(after.sublist(0, before.length), before);
    },
  );

  test('a failed request leaves the conversation as it was', () async {
    final subject = builder([
      () => http.Response('{"error": {"message": "bad"}}', 401),
      ok([call(counter())]),
    ]);
    await expectLater(
      subject.request('一回目'),
      throwsA(
        isA<ClaudeException>().having(
          (e) => e.message,
          'message',
          contains('キー'),
        ),
      ),
    );
    await subject.request('二回目');
    expect(requests.last['messages'], hasLength(1));
    expect(jsonEncode(requests.last), isNot(contains('一回目')));
  });

  test('retries when overloaded, and gives up on a cut-off stream', () async {
    final subject = builder([
      () => http.Response('', 529),
      ok([call(counter())]),
      () => http.Response('data: {"type":"message_start"}\n\n', 200),
    ]);
    expect(await subject.request('a'), isA<BuiltApp>());
    await expectLater(subject.request('b'), throwsA(isA<ClaudeException>()));
  });

  test('does not run a tool call that was cut short or refused', () async {
    for (final reason in ['max_tokens', 'refusal']) {
      final subject = builder([
        ok([call(counter())], reason),
      ]);
      await expectLater(subject.request('a'), throwsA(isA<ClaudeException>()));
    }
  });

  test(
    'after a fallback, drops what the first model left unfinished',
    () async {
      final subject = builder([
        ok([
          {'type': 'thinking', 'thinking': '', 'signature': 'old'},
          call(counter({'name': '古い'}), 'toolu_old'),
          {
            'type': 'fallback',
            'from': {'model': 'a'},
            'to': {'model': 'b'},
          },
          call(counter(), 'toolu_new'),
        ]),
        ok([
          {'type': 'text', 'text': 'はい'},
        ], 'end_turn'),
      ]);
      final result = await subject.request('a') as BuiltApp;
      expect(result.manifest['name'], 'カウンター');
      await subject.request('b');
      final sent = jsonEncode(requests.last['messages']);
      expect(sent, isNot(contains('toolu_old')));
      expect(sent, contains('fallback'));
    },
  );
}
