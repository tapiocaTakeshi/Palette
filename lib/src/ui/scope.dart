import 'package:flutter/widgets.dart';

import '../genui/app_builder.dart';
import '../llm/cloud_accounts.dart';
import '../llm/model_library.dart';
import '../model/mini_app.dart';
import '../runtime/workspace.dart';
import 'samples.dart';

/// Makes what the pages share available to them.
class PaletteScope extends InheritedWidget {
  const PaletteScope({
    super.key,
    required this.workspace,
    required this.library,
    required this.accounts,
    required this.samples,
    required this.createBuilder,
    required this.releaseModel,
    required super.child,
  });

  final Workspace workspace;
  final ModelLibrary library;
  final CloudAccounts accounts;
  final Samples samples;

  /// Starts to change [editing], or to make a new app.
  final AppBuilder Function(MiniApp? editing) createBuilder;

  /// Frees the memory of the model when no more apps are being built.
  final VoidCallback releaseModel;

  static PaletteScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteScope>()!;

  @override
  bool updateShouldNotify(PaletteScope oldWidget) =>
      workspace != oldWidget.workspace ||
      library != oldWidget.library ||
      accounts != oldWidget.accounts;
}
