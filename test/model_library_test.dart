import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:palette/src/llm/hub.dart';
import 'package:palette/src/llm/local_model.dart';
import 'package:palette/src/llm/model_catalogue.dart';
import 'package:palette/src/llm/model_library.dart';
import 'package:palette/src/storage/palette_store.dart';

class FakeFiles implements ModelFiles {
  final Set<String> files = {};
  Object? failure;

  /// Completes the download in progress.
  Completer<void> arrived = Completer();

  @override
  bool get supported => true;

  @override
  Future<Set<String>> present(Iterable<LocalModel> models) async => {
    for (final model in models)
      if (files.contains(model.id)) model.id,
  };

  @override
  Future<void> download(
    LocalModel model, {
    required void Function(double? progress) onProgress,
    required Future<void> cancelled,
  }) async {
    if (failure case final failure?) throw failure;
    onProgress(0.5);
    onProgress(0.5001);
    var stopped = false;
    await Future.any([arrived.future, cancelled.then((_) => stopped = true)]);
    if (stopped) throw const DownloadCancelled();
    files.add(model.id);
  }

  @override
  Future<void> delete(LocalModel model) async => files.remove(model.id);
}

const small = LocalModel(repo: 'a/s', file: 's.gguf', name: 'S', bytes: 1);
const large = LocalModel(repo: 'a/l', file: 'l.gguf', name: 'L', bytes: 2);
const own = LocalModel(repo: 'me/o', file: 'o.gguf', name: 'O', bytes: 3);

void main() {
  late FakeFiles files;
  late MemoryStore store;
  ModelLibrary library() =>
      ModelLibrary(files: files, store: store, catalogue: const [small, large]);

  setUp(() {
    files = FakeFiles();
    store = MemoryStore();
  });

  test('a downloaded model is used, now and after a restart', () async {
    files.files.add(small.id);
    final subject = library();
    await subject.load();
    expect(subject.selected, small);

    var notified = 0;
    subject.addListener(() => notified++);
    final download = subject.download(large);
    expect(subject.isDownloading(large), isTrue);
    expect(subject.progress(large), 0.5);
    expect(notified, 2);
    files.arrived.complete();
    await download;
    expect(subject.selected, large);

    final restarted = library();
    await restarted.load();
    expect(restarted.selected, large);
    restarted.select(small);
    expect(restarted.selected, small);
    await restarted.delete(small);
    expect(restarted.selected, large);
  });

  test('a cancelled or failed download changes nothing', () async {
    final subject = library();
    await subject.load();
    final download = subject.download(small);
    subject.cancel(small);
    await download;
    expect(subject.selected, isNull);
    expect(subject.error(small), isNull);

    files.failure = StateError('no space');
    await subject.download(small);
    expect(subject.isDownloading(small), isFalse);
    expect(subject.error(small), isNotNull);
  });

  test('a model the user adds stays on the list until deleted', () async {
    files.arrived.complete();
    final subject = library();
    await subject.load();
    subject.add(own);
    await pumpEventQueue();
    final restarted = library();
    await restarted.load();
    expect(restarted.models.last.id, own.id);
    expect(restarted.selected?.name, 'O');
    await restarted.delete(restarted.models.last);
    expect(restarted.models, hasLength(2));
  });

  test('the catalogue names each model once', () {
    expect(modelCatalogue, isNotEmpty);
    expect({
      for (final m in modelCatalogue) m.id,
    }, hasLength(modelCatalogue.length));
    for (final model in modelCatalogue) {
      expect(model.note, isNotEmpty);
      expect(model.license, isNotEmpty);
      expect(model.memory, lessThanOrEqualTo(8));
    }
  });

  group('Hugging Face', () {
    Hub hub(Object? json, [int status = 200]) => Hub(
      MockClient(
        (request) async =>
            http.Response.bytes(utf8.encode(jsonEncode(json)), status),
      ),
    );

    test('offers whole language models only, small ones first', () async {
      final files = await hub({
        'gated': false,
        'cardData': {'license': 'mit'},
        'siblings': [
          {'rfilename': 'README.md', 'size': 1},
          {'rfilename': 'M-Q8_0.gguf', 'size': 800},
          {'rfilename': 'sub/M-Q4_K_M.gguf', 'size': 400},
          {'rfilename': 'mmproj-F16.gguf', 'size': 10},
          {'rfilename': 'M-F16-00001-of-00002.gguf', 'size': 20},
        ],
      }).files('a/M');
      expect([for (final f in files) f.name], ['M-Q4_K_M', 'M-Q8_0']);
      expect(files.first.id, 'hf://a/M/sub/M-Q4_K_M.gguf');
      expect(files.first.license, 'mit');
    });

    test('explains what goes wrong', () async {
      for (final call in [
        hub(null, 500).search('a'),
        hub({'gated': 'manual', 'siblings': <Object?>[]}).files('a/M'),
      ]) {
        await expectLater(call, throwsA(isA<HubException>()));
      }
    });
  });
}
