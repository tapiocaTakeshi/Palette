import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/genui/app_builder.dart';
import 'src/genui/builder_prompt.dart';
import 'src/genui/claude_client.dart';
import 'src/runtime/workspace.dart';
import 'src/storage/app_settings.dart';
import 'src/storage/palette_store.dart';
import 'src/ui/home_page.dart';
import 'src/ui/look.dart';
import 'src/ui/samples.dart';
import 'src/ui/scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final workspace = Workspace(PreferencesStore());
  final settings = AppSettings();
  final samples = await Samples.load(rootBundle);
  await Future.wait([workspace.load(), settings.load()]);
  runApp(
    PaletteApp(workspace: workspace, settings: settings, samples: samples),
  );
}

class PaletteApp extends StatefulWidget {
  const PaletteApp({
    super.key,
    required this.workspace,
    required this.settings,
    required this.samples,
  });

  final Workspace workspace;
  final AppSettings settings;
  final Samples samples;

  @override
  State<PaletteApp> createState() => _PaletteAppState();
}

class _PaletteAppState extends State<PaletteApp> {
  late final AppLifecycleListener _lifecycle;
  late final String _systemPrompt = builderSystemPrompt(
    widget.samples.promptExamples,
  );

  @override
  void initState() {
    super.initState();
    // The system may end the app at any time once it is hidden.
    _lifecycle = AppLifecycleListener(onHide: widget.workspace.flush);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PaletteScope(
    workspace: widget.workspace,
    settings: widget.settings,
    samples: widget.samples,
    createBuilder: (editing) => AppBuilder(
      client: ClaudeClient(
        apiKey: widget.settings.apiKey,
        model: widget.settings.model,
      ),
      systemPrompt: _systemPrompt,
      others: [
        for (final app in widget.workspace.apps)
          if (app.id != editing?.id) app,
      ],
      editing: editing,
    ),
    child: MaterialApp(
      title: 'Palette',
      debugShowCheckedModeBanner: false,
      theme: paletteTheme(Brightness.light),
      darkTheme: paletteTheme(Brightness.dark),
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const HomePage(),
    ),
  );
}
