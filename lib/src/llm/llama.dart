import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';

import '../genui/app_builder.dart';
import 'local_model.dart';
import 'model_library.dart';

/// Keeps model files where llama.cpp finds them: in the app's cache folder,
/// which is not part of the phone's backup.
class LlamaFiles implements ModelFiles {
  LlamaFiles([DefaultModelDownloadManager? manager])
    : _manager = manager ?? DefaultModelDownloadManager();

  final DefaultModelDownloadManager _manager;

  /// A browser neither keeps files of this size nor has the memory for them.
  @override
  bool get supported => !kIsWeb;

  @override
  Future<Set<String>> present(Iterable<LocalModel> models) async => {
    for (final model in models)
      if (await _isPresent(model)) model.id,
  };

  Future<bool> _isPresent(LocalModel model) async {
    try {
      // This also notices a file that was cut short.
      await _manager.ensureModel(
        ModelSource.parse(model.id),
        options: ModelLoadOptions(cachePolicy: ModelCachePolicy.cacheOnly),
      );
      return true;
    } on LlamaException {
      return false;
    }
  }

  @override
  Future<void> download(
    LocalModel model, {
    required void Function(double? progress) onProgress,
    required Future<void> cancelled,
  }) async {
    final token = ModelDownloadCancelToken();
    unawaited(cancelled.then((_) => token.cancel()));
    try {
      await _manager.ensureModel(
        ModelSource.parse(model.id),
        options: ModelLoadOptions(cancelToken: token),
        onProgress: (progress) => onProgress(
          progress.fraction ??
              (progress.receivedBytes / model.bytes).clamp(0, 1).toDouble(),
        ),
      );
    } on LlamaException {
      if (!token.isCancelled) rethrow;
      // Nobody would find the gigabytes that are already here.
      await delete(model);
      throw const DownloadCancelled();
    }
  }

  @override
  Future<void> delete(LocalModel model) async {
    final key = ModelSource.parse(model.id).cacheKey;
    await _manager.remove(key);
    await _manager.removePartialDownload(key);
  }
}

/// Runs the model the user chose with llama.cpp.
///
/// A loaded model takes gigabytes of memory, so it stays only from the first
/// request until [release].
class LlamaGenerator implements TextGenerator {
  LlamaGenerator(this._library);

  final ModelLibrary _library;

  LlamaEngine? _engine;
  String? _loaded;
  bool _stopped = false;

  /// What is going on with the model, one thing after the other.
  Future<void> _last = Future.value();

  @override
  Stream<String> generate({
    required String system,
    required String prompt,
    required String grammar,
    int attempt = 0,
  }) async* {
    final before = _last;
    final done = Completer<void>();
    _last = done.future;
    await before;
    _stopped = false;
    try {
      final engine = await _load();
      if (_stopped) return;
      final reply = engine.create(
        [
          LlamaChatMessage.fromText(role: LlamaChatRole.system, text: system),
          LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
        ],
        params: GenerationParams(
          maxTokens: 1500,
          temp: attempt == 0 ? 0.2 : 0.6,
          topK: 40,
          topP: 0.9,
          // JSON repeats itself. A penalty would push the model off the names
          // it has declared.
          penalty: 1,
          grammar: grammar,
        ),
        enableThinking: false,
      );
      await for (final chunk in reply) {
        if (chunk.text.isNotEmpty) yield chunk.text;
      }
    } on LlamaException catch (error) {
      debugPrint('Generation failed: $error');
      if (_stopped) return;
      throw const BuildException(
        'この AI モデルを動かせませんでした。ほかのアプリを閉じるか、設定で小さいモデルに変えてお試しください。',
      );
    } finally {
      done.complete();
    }
  }

  Future<LlamaEngine> _load() async {
    final model = _library.selected;
    if (model == null) {
      throw const BuildException('設定で AI モデルをダウンロードしてください。');
    }
    final current = _engine;
    if (current != null && _loaded == model.id) return current;
    await _unload();
    final engine = _engine = LlamaEngine(LlamaBackend());
    _loaded = model.id;
    try {
      await engine.setModel(
        LlamaModel(ModelSource.parse(model.id)),
        params: const ModelParams(contextSize: 6144),
        download: ModelLoadOptions(cachePolicy: ModelCachePolicy.cacheOnly),
      );
    } on Object {
      await _unload();
      rethrow;
    }
    return engine;
  }

  Future<void> _unload() async {
    final engine = _engine;
    _engine = null;
    _loaded = null;
    await engine?.dispose();
  }

  @override
  void stop() {
    _stopped = true;
    _engine?.cancelGeneration();
  }

  @override
  Future<void> release() => _last = _last.then((_) => _unload());
}
