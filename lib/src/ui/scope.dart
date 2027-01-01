import 'package:flutter/widgets.dart';

import '../genui/app_builder.dart';
import '../model/mini_app.dart';
import '../runtime/workspace.dart';
import '../storage/app_settings.dart';
import 'samples.dart';

/// Makes what the pages share available to them.
class PaletteScope extends InheritedWidget {
  const PaletteScope({
    super.key,
    required this.workspace,
    required this.settings,
    required this.samples,
    required this.createBuilder,
    required super.child,
  });

  final Workspace workspace;
  final AppSettings settings;
  final Samples samples;

  /// Starts a conversation that changes [editing], or makes a new app.
  final AppBuilder Function(MiniApp? editing) createBuilder;

  static PaletteScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteScope>()!;

  @override
  bool updateShouldNotify(PaletteScope oldWidget) =>
      workspace != oldWidget.workspace || settings != oldWidget.settings;
}
