import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime/mini_app_runtime.dart';
import 'look.dart';

/// Shows a running mini app in its own colour, and runs its timers while it
/// is on screen.
class MiniAppView extends StatefulWidget {
  const MiniAppView(this.runtime, {super.key});

  final MiniAppRuntime runtime;

  @override
  State<MiniAppView> createState() => _MiniAppViewState();
}

class _MiniAppViewState extends State<MiniAppView> {
  @override
  void initState() {
    super.initState();
    widget.runtime.resume();
  }

  @override
  void didUpdateWidget(MiniAppView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      oldWidget.runtime.pause();
      widget.runtime.resume();
    }
  }

  @override
  void dispose() {
    widget.runtime.pause();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: paletteTheme(
      Theme.of(context).brightness,
      paint: paintOf(widget.runtime.app.color),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: A2uiSurface(
        surface: widget.runtime.surface,
        fallbacks: A2uiFallbacks(
          error: (context, info) => const Text('この部分は表示できません'),
        ),
      ),
    ),
  );
}
