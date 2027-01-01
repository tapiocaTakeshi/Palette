import 'dart:async';

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';

import '../genui/palette_catalog.dart';
import '../model/mini_app.dart';
import 'expression.dart';

/// What a runtime tells the workspace that owns it.
abstract interface class RuntimeHost {
  /// The data of [runtime] changed.
  void onDataChanged(MiniAppRuntime runtime);

  /// The app sent [value] through its event output [output].
  void onEmit(MiniAppRuntime runtime, Port output, Object? value);

  /// The app asks to show the app that [output] is linked to.
  void onOpenLinked(MiniAppRuntime runtime, Port output);

  /// The app has something to tell the user.
  void onMessage(MiniAppRuntime runtime, String message);
}

/// A running mini app.
///
/// The A2UI surface holds the only copy of the app's data. Components write
/// to it directly, handlers write to it through steps, and the computed paths
/// are brought up to date after every write. A runtime needs no widget, so an
/// app can receive data from a linked app while it is closed.
class MiniAppRuntime {
  MiniAppRuntime({
    required this.app,
    required this.host,
    Map<String, Object?>? savedData,
    this.now = DateTime.now,
  }) {
    _processor = MessageProcessor<ComponentImplementation>(
      catalogs: [paletteCatalog],
      onAction: (action) => _guard(() => handle(action.name, action.context)),
      // The processor would send a call it cannot resolve to an agent. There
      // is none, and validation has rejected such calls.
      outboundListener: (_) {},
    );
    _processor.model.onSurfaceCreated.subscribe((s) => surface = s);
    _processor.processMessages([
      createSurfaceMessage(app.manifest, data: {...app.data, ...?savedData}),
    ]);
    _watch = data.subscribe<Object?>('/', (_) => _afterWrite());
    _recompute();
  }

  final MiniApp app;
  final RuntimeHost host;
  final DateTime Function() now;

  late final MessageProcessor<ComponentImplementation> _processor;
  late final SurfaceModel<ComponentImplementation> surface;
  late final DataSubscription<Object?> _watch;
  final List<Timer> _timers = [];

  /// How many steps may run in answer to one event.
  static const int _maxSteps = 5000;
  int _stepsLeft = 0;
  int _running = 0;
  bool _recomputing = false;
  bool _changedWhileRunning = false;
  bool _disposed = false;

  DataModel get data => surface.dataModel;

  Map<String, Object?> get state => data.get('/')! as Map<String, Object?>;

  ExpressionScope _scope(Object? event) =>
      ExpressionScope(state: state, event: event, now: now);

  /// The current value of the value output [port].
  Object? outputValue(Port port) => data.get(port.path!);

  /// Gives [value] to the input [port], as a linked app does.
  void receive(Port port, Object? value) {
    if (port.kind == PortKind.value) {
      if (!jsonEquals(data.get(port.path!), value)) {
        _guard(() => data.set(port.path!, value));
      }
    } else {
      final event = value is Map<String, Object?> ? value : {'value': value};
      _guard(() => handle(port.handler!, event));
    }
  }

  /// Runs the handler [name] with [event]. The host hears of the changes once,
  /// after the last step.
  void handle(String name, Map<String, Object?> event) {
    final steps = app.handlers[name];
    if (steps == null) return;
    if (_running == 0) _stepsLeft = _maxSteps;
    _running++;
    try {
      _run(steps, _scope(event));
    } finally {
      _running--;
      if (_running == 0 && _changedWhileRunning) {
        _changedWhileRunning = false;
        host.onDataChanged(this);
      }
    }
  }

  void _run(List<Object?> steps, ExpressionScope scope) {
    for (final Map<String, Object?> step in steps.cast()) {
      if (--_stepsLeft < 0) {
        throw const ExpressionException('処理が多すぎるため中断しました');
      }
      Object? eval(String key, [ExpressionScope? inner]) =>
          Expression.parse(step[key]! as String).evaluate(inner ?? scope);
      List<Object?> listAt(String path) =>
          List.of(data.get(path) as List<Object?>? ?? const []);

      switch (step) {
        case {'set': final String path}:
          data.set(path, eval('value'));
        case {'append': final String path}:
          data.set(path, listAt(path)..add(eval('value')));
        case {'update': final String path}:
          final list = listAt(path);
          data.set(path, [
            for (final (i, item) in list.indexed)
              if (step['where'] != null &&
                  !isTruthy(eval('where', scope.withItem(item, i))))
                item
              else
                _updated(item, eval('value', scope.withItem(item, i))),
          ]);
        case {'remove': final String path}:
          final list = listAt(path);
          data.set(path, [
            for (final (i, item) in list.indexed)
              if (!isTruthy(eval('where', scope.withItem(item, i)))) item,
          ]);
        case {'if': _}:
          final branch = isTruthy(eval('if')) ? step['then'] : step['else'];
          _run(branch as List<Object?>? ?? const [], scope);
        case {'each': _}:
          final list = eval('each');
          if (list is! List<Object?>) break;
          for (final (i, item) in list.indexed) {
            _run(step['do']! as List<Object?>, scope.withItem(item, i));
          }
        case {'run': final String handler}:
          _run(app.handlers[handler]!, scope);
        case {'emit': final String output}:
          host.onEmit(this, app.output(output)!, eval('value'));
        case {'open': final String output}:
          host.onOpenLinked(this, app.output(output)!);
        case {'message': _}:
          host.onMessage(this, displayText(eval('message')));
      }
    }
  }

  static Object? _updated(Object? item, Object? change) =>
      item is Map<String, Object?> && change is Map<String, Object?>
      ? {...item, ...change}
      : change;

  void _afterWrite() {
    if (_disposed || _recomputing) return;
    _recompute();
    if (_running > 0) {
      _changedWhileRunning = true;
    } else {
      host.onDataChanged(this);
    }
  }

  void _recompute() {
    _recomputing = true;
    try {
      for (final MapEntry(key: path, value: source) in app.computed.entries) {
        try {
          final value = Expression.parse(source).evaluate(_scope(null));
          if (!jsonEquals(data.get(path), value)) data.set(path, value);
        } on ExpressionException {
          // A value that cannot be computed yet, such as the days until a date
          // nobody has entered, shows as nothing.
          data.set(path, null);
        }
      }
    } finally {
      _recomputing = false;
    }
  }

  void _guard(void Function() body) {
    try {
      body();
    } on ExpressionException catch (error) {
      host.onMessage(this, 'うまく処理できませんでした: $error');
    } on A2uiError catch (error) {
      host.onMessage(this, 'うまく処理できませんでした: ${error.message}');
    }
  }

  /// Starts the app's timers, which run only while it is on screen.
  void resume() {
    if (_timers.isNotEmpty) return;
    for (final timer in app.timers) {
      _timers.add(
        Timer.periodic(Duration(seconds: timer.seconds), (_) {
          _guard(() {
            final condition = Expression.parse(timer.condition);
            if (isTruthy(condition.evaluate(_scope(null)))) {
              handle(timer.handler, const {});
            }
          });
        }),
      );
    }
  }

  void pause() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  void dispose() {
    _disposed = true;
    pause();
    _watch.unsubscribe();
    _processor.dispose();
  }
}

/// The A2UI message that renders [manifest] with [data].
Map<String, Object?> createSurfaceMessage(
  Map<String, Object?> manifest, {
  required Map<String, Object?> data,
}) => {
  'version': A2uiProtocolVersion.v1_0.jsonValue,
  'createSurface': {
    'surfaceId': 'app',
    'catalogId': paletteCatalogId,
    'components': manifest['components'],
    'dataModel': data,
  },
};
