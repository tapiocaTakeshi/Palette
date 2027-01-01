import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palette/src/genui/app_builder.dart';
import 'package:palette/src/llm/cloud.dart';
import 'package:palette/src/llm/cloud_accounts.dart';
import 'package:palette/src/llm/cloud_provider.dart';
import 'package:palette/src/storage/palette_store.dart';

import 'app_builder_test.dart' show FakeGenerator;
import 'blueprint_test.dart' show blueprint, expenses;

CloudAccount account(CloudProvider provider, {String model = 'm'}) =>
    CloudAccount(
      provider: provider,
      apiKey: 'key',
      model: model,
      baseUrl: provider.baseUrl.isEmpty
          ? 'https://own.example/v1/'
          : provider.baseUrl,
    );

http.Response json(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

http.Response events(List<Object?> events) => http.Response.bytes(
  utf8.encode([for (final e in events) 'data: ${jsonEncode(e)}\n\n'].join()),
  200,
);

void main() {
  late List<http.Request> requests;

  CloudGenerator generator(CloudAccount account, List<http.Response> replies) {
    requests = [];
    return CloudGenerator(
      () => account,
      pause: Duration.zero,
      createClient: () => MockClient((request) async {
        requests.add(request);
        return replies[requests.length - 1];
      }),
    );
  }

  Future<String> reply(CloudGenerator generator) =>
      generator.generate(system: 'S', prompt: 'P', grammar: 'G').join();
  Map<String, Object?> body() =>
      jsonDecode(requests.last.body) as Map<String, Object?>;

  test('asks Claude in its own format', () async {
    final text = await reply(
      generator(account(CloudProvider.anthropic, model: 'claude-opus-5-6'), [
        events([
          {'type': 'message_start', 'message': <String, Object?>{}},
          {
            'type': 'content_block_delta',
            'delta': {'type': 'thinking_delta', 'thinking': 'x'},
          },
          for (final text in ['{"あ', '":1}'])
            {
              'type': 'content_block_delta',
              'delta': {'type': 'text_delta', 'text': text},
            },
          {
            'type': 'message_delta',
            'delta': {'stop_reason': 'end_turn'},
          },
        ]),
      ]),
    );
    expect(text, '{"あ":1}');
    expect('${requests.single.url}', 'https://api.anthropic.com/v1/messages');
    expect(requests.single.headers['x-api-key'], 'key');
    expect(requests.single.headers, isNot(contains('authorization')));
    expect(body()['fallbacks'], 'default');
    expect(jsonEncode(body()['system']), contains('Reply with the JSON alone'));
  });

  test('asks every other service in the format of OpenAI', () async {
    for (final provider in CloudProvider.values) {
      if (provider == CloudProvider.anthropic) continue;
      final text = await reply(
        generator(account(provider), [
          events([
            {
              'choices': [
                {
                  'delta': {'role': 'assistant', 'content': null},
                },
              ],
            },
            {
              'choices': [
                {
                  'delta': {'content': 'はい'},
                },
              ],
            },
            {'choices': <Object?>[], 'usage': <String, Object?>{}},
          ]),
        ]),
      );
      expect(text, 'はい');
      expect(requests.single.url.path, endsWith('/chat/completions'));
      expect(requests.single.url.path, isNot(contains('//')));
      expect(requests.single.headers['authorization'], 'Bearer key');
      expect(body().keys, unorderedEquals(['model', 'stream', 'messages']));
    }
  });

  test('asks again when a service is busy, but not with a bad key', () async {
    final busy = generator(account(CloudProvider.openAi), [
      json(null, 503),
      events([
        {
          'choices': [
            {
              'delta': {'content': 'ok'},
            },
          ],
        },
      ]),
    ]);
    expect(await reply(busy), 'ok');
    expect(requests, hasLength(2));

    for (final (status, body, message) in [
      (
        401,
        {
          'error': {'message': 'bad'},
        },
        'API キー',
      ),
      (402, {'error': 'no money'}, 'no money'),
      (
        400,
        [
          {
            'error': {'message': 'unknown model'},
          },
        ],
        'unknown model',
      ),
    ]) {
      await expectLater(
        reply(generator(account(CloudProvider.gemini), [json(body, status)])),
        throwsA(
          isA<BuildException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
      expect(requests, hasLength(1));
    }
  });

  test('builds an app from a reply with text around the JSON', () async {
    final answer = jsonEncode(blueprint(name: 'おやつ', lists: [expenses]));
    final app = await AppBuilder(
      generator: FakeGenerator([
        '<think>{hm}</think>Here:\n```json\n$answer\n```',
      ]),
      systemPrompt: '',
      others: const [],
    ).request('おやつ');
    expect(app.manifest['name'], 'おやつ');
  });

  test('lists the models that write, newest first', () async {
    Future<List<String>> list(CloudProvider provider, Object? body) =>
        listCloudModels(account(provider), MockClient((_) async => json(body)));
    expect(
      await list(CloudProvider.openAi, {
        'data': [
          {'id': 'old', 'created': 1},
          {'id': 'text-embedding-9', 'created': 9},
          {'id': 'new', 'created': 5},
        ],
      }),
      ['new', 'old'],
    );
    expect(
      await list(CloudProvider.gemini, {
        'data': [
          {'id': 'models/gemini-b'},
          {'id': 'models/gemini-a'},
        ],
      }),
      ['gemini-b', 'gemini-a'],
    );
    expect(
      await list(CloudProvider.openRouter, {
        'data': [
          {
            'id': 'a/draws',
            'architecture': {
              'output_modalities': ['image'],
            },
          },
          {
            'id': 'a/image-reader',
            'architecture': {
              'output_modalities': ['text'],
            },
          },
        ],
      }),
      ['a/image-reader'],
    );
    await expectLater(
      listCloudModels(
        account(CloudProvider.groq),
        MockClient((_) async => json({'error': <String, Object?>{}}, 401)),
      ),
      throwsA(isA<CloudException>()),
    );
  });

  test('keeps keys apart from the other settings', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = MemoryStore();
    final accounts = CloudAccounts(store);
    await accounts.load();
    expect(accounts.selected, isNull);
    await accounts.put(account(CloudProvider.mistral));
    await accounts.put(account(CloudProvider.openAi, model: 'gpt'));
    expect(store.documents.values.join(), isNot(contains('key')));

    final restarted = CloudAccounts(store);
    await restarted.load();
    expect(restarted.selected?.model, 'gpt');
    expect(restarted[CloudProvider.mistral]?.apiKey, 'key');
    await restarted.remove(CloudProvider.openAi);
    expect(restarted.selected, isNull);
    restarted.select(CloudProvider.mistral);
    expect(restarted.selected?.provider, CloudProvider.mistral);
    restarted.select(null);
    expect(restarted.selected, isNull);
  });

  test('a request goes to the service or to the device', () async {
    var cloud = true;
    final chosen = ChosenGenerator(
      useCloud: () => cloud,
      cloud: FakeGenerator(['cloud']),
      local: FakeGenerator(['local']),
    );
    expect(
      await chosen.generate(system: '', prompt: '', grammar: '').join(),
      'cloud',
    );
    cloud = false;
    expect(
      await chosen.generate(system: '', prompt: '', grammar: '').join(),
      'local',
    );
  });
}
