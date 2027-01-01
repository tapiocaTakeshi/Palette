import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../storage/palette_store.dart';
import 'local_model.dart';
import 'model_catalogue.dart';

/// Fetches model files and keeps them on the device.
abstract interface class ModelFiles {
  /// Whether this platform can keep and run models at all.
  bool get supported;

  /// The ids of those of [models] that are on the device in full.
  Future<Set<String>> present(Iterable<LocalModel> models);

  /// Downloads [model], going on where an earlier attempt failed. What there
  /// is of it is deleted if the user ends the download.
  /// [onProgress] gets the share that is done, or null while it is unknown.
  Future<void> download(
    LocalModel model, {
    required void Function(double? progress) onProgress,
    required Future<void> cancelled,
  });

  /// Deletes [model], and what there is of it if it is incomplete.
  Future<void> delete(LocalModel model);
}

/// The download was ended by the user.
class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// The models the user can choose from, which of them are on the device, and
/// which one builds the apps.
class ModelLibrary extends ChangeNotifier {
  ModelLibrary({
    required this._files,
    required this._store,
    this._catalogue = modelCatalogue,
  });

  final ModelFiles _files;
  final PaletteStore _store;
  final List<LocalModel> _catalogue;

  final List<LocalModel> _added = [];
  final Set<String> _present = {};
  final Map<String, _Download> _downloads = {};
  final Map<String, String> _errors = {};
  String? _selected;

  static const _document = 'models';

  bool get supported => _files.supported;

  /// The suggested models, and after them the ones the user added.
  List<LocalModel> get models => [..._catalogue, ..._added];

  bool isAdded(LocalModel model) => _added.any((m) => m.id == model.id);
  bool isPresent(LocalModel model) => _present.contains(model.id);
  bool isDownloading(LocalModel model) => _downloads.containsKey(model.id);

  /// How much of [model] is downloaded, or null while that is unknown.
  double? progress(LocalModel model) => _downloads[model.id]?.progress;
  String? error(LocalModel model) => _errors[model.id];

  /// The model that builds the apps, or null if none is on the device.
  LocalModel? get selected {
    final present = models.where(isPresent);
    return present.where((m) => m.id == _selected).firstOrNull ??
        present.firstOrNull;
  }

  Future<void> load() async {
    try {
      final json = jsonDecode(await _store.read(_document) ?? '{}');
      if (json is Map<String, Object?>) {
        if (json['selected'] case final String id) _selected = id;
        if (json['added'] case final List<Object?> added) {
          _added.addAll(added.map(LocalModel.fromJson).nonNulls);
        }
      }
    } on FormatException catch (error) {
      debugPrint('The list of models cannot be read: $error');
    }
    try {
      if (supported) _present.addAll(await _files.present(models));
    } on Object catch (error) {
      debugPrint('The model files cannot be listed: $error');
    }
    notifyListeners();
  }

  Future<void> _save() => _store.write(
    _document,
    jsonEncode({'selected': _selected, 'added': _added}),
  );

  void select(LocalModel model) {
    _selected = model.id;
    notifyListeners();
    unawaited(_save());
  }

  /// Puts [model] on the list, and starts to download it.
  void add(LocalModel model) {
    if (!models.any((m) => m.id == model.id)) {
      _added.add(model);
      unawaited(_save());
    }
    unawaited(download(model));
  }

  /// Downloads [model] and then uses it.
  Future<void> download(LocalModel model) async {
    if (isPresent(model) || isDownloading(model)) return;
    final download = _downloads[model.id] = _Download();
    _errors.remove(model.id);
    notifyListeners();
    try {
      await _files.download(
        model,
        onProgress: (progress) {
          // Only what can be seen, or the page would be rebuilt all the time.
          final shown = progress == null ? null : (progress * 1000).floor();
          if (shown == download.shown) return;
          download.shown = shown;
          notifyListeners();
        },
        cancelled: download.cancelled.future,
      );
      _present.add(model.id);
      _selected = model.id;
      unawaited(_save());
    } on DownloadCancelled {
      // That is what the user wanted.
    } on Object catch (error) {
      debugPrint('Download failed: $error');
      _errors[model.id] = 'ダウンロードできませんでした。通信と空き容量を確かめて、もう一度お試しください。';
    } finally {
      _downloads.remove(model.id);
      notifyListeners();
    }
  }

  void cancel(LocalModel model) {
    final cancelled = _downloads[model.id]?.cancelled;
    if (cancelled != null && !cancelled.isCompleted) cancelled.complete();
  }

  /// Deletes the file of [model]. A model the user added also leaves the list.
  Future<void> delete(LocalModel model) async {
    if (isDownloading(model)) return;
    try {
      await _files.delete(model);
    } on Object catch (error) {
      debugPrint('Delete failed: $error');
      _errors[model.id] = '削除できませんでした。時間をおいて、もう一度お試しください。';
      notifyListeners();
      return;
    }
    _present.remove(model.id);
    _errors.remove(model.id);
    _added.removeWhere((m) => m.id == model.id);
    notifyListeners();
    unawaited(_save());
  }
}

class _Download {
  final Completer<void> cancelled = Completer();

  /// In thousandths.
  int? shown;
  double? get progress => shown == null ? null : shown! / 1000;
}
