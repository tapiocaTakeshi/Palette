import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../model/app_link.dart';
import '../model/mini_app.dart';
import '../storage/palette_store.dart';
import 'expression.dart';
import 'manifest_validator.dart';
import 'mini_app_runtime.dart';

/// Something a running app, or a link, wants shown.
sealed class WorkspaceNotice {
  const WorkspaceNotice(this.appId);

  /// The app it came from.
  final String appId;
}

class MessageNotice extends WorkspaceNotice {
  const MessageNotice(super.appId, this.text);
  final String text;
}

class OpenAppNotice extends WorkspaceNotice {
  const OpenAppNotice(super.appId, this.target);
  final String target;
}

/// The user's mini apps, their data, and the links between them.
///
/// Changes are saved as they are made. Links deliver whether or not the apps
/// at either end are open.
class Workspace extends ChangeNotifier implements RuntimeHost {
  Workspace(this._store);

  final PaletteStore _store;
  static const _uuid = Uuid();

  final List<MiniApp> _apps = [];
  final List<AppLink> _links = [];
  final Map<String, Map<String, Object?>> _savedData = {};
  final Map<String, MiniAppRuntime> _runtimes = {};

  /// Ids in the saved index whose app could not be read. They stay in the
  /// index so that saving does not lose them.
  final List<String> _unreadable = [];

  /// The last value each link delivered, so that a change elsewhere in an app
  /// does not overwrite what the user entered in a linked one.
  final Map<String, Object?> _delivered = {};

  final Set<String> _unsaved = {};
  Timer? _saveTimer;
  Future<void> _writes = Future.value();

  /// How many links one change may pass through, which ends a circle of links
  /// whose values never settle.
  static const int _maxHops = 12;
  int _hops = 0;

  final _notices = StreamController<WorkspaceNotice>.broadcast();

  List<MiniApp> get apps => List.unmodifiable(_apps);
  List<AppLink> get links => List.unmodifiable(_links);
  int get unreadableCount => _unreadable.length;
  Stream<WorkspaceNotice> get notices => _notices.stream;

  MiniApp? app(String id) => _apps.where((app) => app.id == id).firstOrNull;

  Iterable<AppLink> linksOf(String appId) =>
      _links.where((link) => link.fromApp == appId || link.toApp == appId);

  // --- Loading and saving --------------------------------------------------

  Future<void> load() async {
    final index = await _readJson('apps');
    for (final id in index is List ? index.whereType<String>() : <String>[]) {
      try {
        final manifest = await validateManifest(await _readJson('app.$id'));
        _apps.add(MiniApp(id: id, manifest: manifest));
      } on MiniAppFormatException catch (error) {
        debugPrint('Mini app $id cannot be read: $error');
        _unreadable.add(id);
        continue;
      }
      if (await _readJson('data.$id') case final Map<String, Object?> data) {
        _savedData[id] = data;
      }
    }
    final links = await _readJson('links');
    for (final json in links is List ? links : const []) {
      try {
        final link = AppLink.fromJson(json as Map<String, Object?>);
        // A link to an unreadable app is kept until the app is back.
        if (_isIntact(link) || _touchesUnreadable(link)) _links.add(link);
      } on TypeError {
        debugPrint('A link cannot be read: $json');
      }
    }
    notifyListeners();
  }

  Future<Object?> _readJson(String key) async {
    final text = await _store.read(key);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// Writes one document after the ones asked for before it.
  Future<void> _write(String key, Object? json) {
    final text = jsonEncode(json);
    return _enqueue(() => _store.write(key, text));
  }

  Future<void> _enqueue(Future<void> Function() write) =>
      _writes = _writes.then((_) => write()).catchError((Object error) {
        debugPrint('Saving failed: $error');
        _notices.add(MessageNotice('', '保存できませんでした: $error'));
      });

  Future<void> _saveIndex() =>
      _write('apps', [for (final app in _apps) app.id, ..._unreadable]);

  Future<void> _saveLinks() =>
      _write('links', [for (final link in _links) link.toJson()]);

  /// Saves app data that has changed, and completes once everything asked for
  /// so far is written.
  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    for (final id in _unsaved) {
      if (_runtimes[id] case final runtime?) {
        _write('data.$id', runtime.state);
      }
    }
    _unsaved.clear();
    return _writes;
  }

  // --- Apps ----------------------------------------------------------------

  /// The running instance of the app [id], started if it is not running yet.
  MiniAppRuntime runtime(String id) => _runtimes.putIfAbsent(
    id,
    () => MiniAppRuntime(app: app(id)!, host: this, savedData: _savedData[id]),
  );

  /// Adds an app. [manifest] must have passed `validateManifest`.
  MiniApp addApp(Map<String, Object?> manifest) {
    final added = MiniApp(id: _uuid.v4(), manifest: manifest);
    _apps.add(added);
    _write('app.${added.id}', added.manifest);
    _saveIndex();
    notifyListeners();
    return added;
  }

  /// Replaces the definition of the app [id] and keeps the user's data where
  /// the new definition still has a place for it. Returns how many links had
  /// to be removed because a port is gone.
  int updateApp(String id, Map<String, Object?> manifest) {
    final at = _apps.indexWhere((app) => app.id == id);
    final previous = runtime(id).state;
    final updated = _apps[at].withManifest(manifest);
    final data = {
      for (final MapEntry(:key, :value) in updated.data.entries)
        if (previous.containsKey(key) && _sameShape(previous[key], value))
          key: previous[key],
    };
    _stop(id);
    _apps[at] = updated;
    _savedData[id] = data;
    final before = _links.length;
    _links.removeWhere((link) => !_isIntact(link) && !_touchesUnreadable(link));
    _write('app.$id', manifest);
    _write('data.$id', data);
    _saveLinks();
    for (final link in linksOf(id).toList()) {
      _sync(link);
    }
    notifyListeners();
    return before - _links.length;
  }

  static bool _sameShape(Object? a, Object? b) => switch (b) {
    num() => a is num,
    String() => a is String,
    bool() => a is bool,
    List() => a is List,
    Map() => a is Map,
    _ => true,
  };

  /// Puts the data of the app [id] back to what it was when it was made.
  void resetData(String id) {
    _stop(id);
    _savedData.remove(id);
    _enqueue(() => _store.remove('data.$id'));
    for (final link in linksOf(id).toList()) {
      _sync(link);
    }
    notifyListeners();
  }

  void deleteApp(String id) {
    _stop(id);
    _apps.removeWhere((app) => app.id == id);
    _savedData.remove(id);
    _links.removeWhere((link) => link.fromApp == id || link.toApp == id);
    _saveIndex();
    _saveLinks();
    _enqueue(() => _store.remove('app.$id'));
    _enqueue(() => _store.remove('data.$id'));
    notifyListeners();
  }

  void _stop(String id) {
    _unsaved.remove(id);
    _runtimes.remove(id)?.dispose();
  }

  // --- Links ---------------------------------------------------------------

  Port? outputOf(AppLink link) => app(link.fromApp)?.output(link.output);
  Port? inputOf(AppLink link) => app(link.toApp)?.input(link.input);

  bool _isIntact(AppLink link) {
    final output = outputOf(link);
    final input = inputOf(link);
    return output != null && input != null && canLink(output, input);
  }

  bool _touchesUnreadable(AppLink link) =>
      _unreadable.contains(link.fromApp) || _unreadable.contains(link.toApp);

  /// Links [output] of [fromApp] to [input] of [toApp], replacing a link
  /// between the same ports. Returns null if the two do not go together.
  AppLink? connect({
    required String fromApp,
    required String output,
    required String toApp,
    required String input,
    Map<String, String>? mapping,
  }) {
    final from = app(fromApp)?.output(output);
    final to = app(toApp)?.input(input);
    if (fromApp == toApp || from == null || to == null || !canLink(from, to)) {
      return null;
    }
    final link = AppLink(
      id: _uuid.v4(),
      fromApp: fromApp,
      output: output,
      toApp: toApp,
      input: input,
      mapping: mapping ?? suggestMapping(from, to)!,
    );
    _links
      ..removeWhere(link.samePorts)
      ..add(link);
    _saveLinks();
    _sync(link);
    notifyListeners();
    return link;
  }

  void disconnect(String linkId) {
    _links.removeWhere((link) => link.id == linkId);
    _saveLinks();
    notifyListeners();
  }

  /// Brings the input of a value link up to date.
  void _sync(AppLink link) {
    final output = outputOf(link);
    if (output == null || output.kind != PortKind.value) return;
    if (inputOf(link) == null) return;
    final value = jsonCopy(runtime(link.fromApp).outputValue(output));
    _delivered[link.id] = value;
    _deliver(link, value);
  }

  void _deliver(AppLink link, Object? value) {
    if (_hops >= _maxHops) {
      _notices.add(MessageNotice(link.fromApp, '連携が循環しているため、途中で止めました'));
      return;
    }
    _hops++;
    try {
      runtime(link.toApp).receive(inputOf(link)!, link.apply(value));
    } finally {
      _hops--;
    }
  }

  // --- RuntimeHost ---------------------------------------------------------

  @override
  void onDataChanged(MiniAppRuntime runtime) {
    final id = runtime.app.id;
    _unsaved.add(id);
    _saveTimer ??= Timer(const Duration(milliseconds: 400), flush);
    for (final link in _links.where((link) => link.fromApp == id).toList()) {
      final output = outputOf(link);
      if (output == null || output.kind != PortKind.value) continue;
      if (inputOf(link) == null) continue;
      final value = jsonCopy(runtime.outputValue(output));
      if (_delivered.containsKey(link.id) &&
          jsonEquals(_delivered[link.id], value)) {
        continue;
      }
      _delivered[link.id] = value;
      _deliver(link, value);
    }
  }

  @override
  void onEmit(MiniAppRuntime runtime, Port output, Object? value) {
    for (final link in _links.toList()) {
      if (link.fromApp != runtime.app.id || link.output != output.name) {
        continue;
      }
      final input = inputOf(link);
      if (input == null) continue;
      _deliver(link, value);
      _notices.add(
        MessageNotice(
          runtime.app.id,
          '${app(link.toApp)!.name}へ送りました（${input.label}）',
        ),
      );
    }
  }

  @override
  void onOpenLinked(MiniAppRuntime runtime, Port output) {
    final link = _links
        .where(
          (link) =>
              link.fromApp == runtime.app.id &&
              link.output == output.name &&
              inputOf(link) != null,
        )
        .firstOrNull;
    _notices.add(
      link == null
          ? MessageNotice(
              runtime.app.id,
              '「${output.label}」はまだどのアプリにもつながっていません',
            )
          : OpenAppNotice(runtime.app.id, link.toApp),
    );
  }

  @override
  void onMessage(MiniAppRuntime runtime, String message) =>
      _notices.add(MessageNotice(runtime.app.id, message));

  @override
  void dispose() {
    _saveTimer?.cancel();
    for (final runtime in _runtimes.values) {
      runtime.dispose();
    }
    _notices.close();
    super.dispose();
  }
}
