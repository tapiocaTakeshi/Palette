import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/genui/app_builder.dart';
import 'src/genui/blueprint_prompt.dart';
import 'src/llm/cloud.dart';
import 'src/llm/cloud_accounts.dart';
import 'src/llm/llama.dart';
import 'src/llm/model_library.dart';
import 'src/runtime/workspace.dart';
import 'src/storage/palette_store.dart';
import 'src/ui/home_page.dart';
import 'src/ui/look.dart';
import 'src/ui/samples.dart';
import 'src/ui/scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = PreferencesStore();
  final workspace = Workspace(store);
  final library = ModelLibrary(files: LlamaFiles(), store: store);
  final accounts = CloudAccounts(store);
  final samples = await Samples.load(rootBundle);
  await Future.wait([workspace.load(), library.load(), accounts.load()]);
  runApp(
    PaletteApp(
      workspace: workspace,
      library: library,
      samples: samples,
      accounts: accounts,
      generator: ChosenGenerator(
        useCloud: () => accounts.selected != null,
        cloud: CloudGenerator(() => accounts.selected),
        local: LlamaGenerator(library),
      ),
    ),
  );
}

class PaletteApp extends StatefulWidget {
  const PaletteApp({
    super.key,
    required this.workspace,
    required this.library,
    required this.accounts,
    required this.samples,
    required this.generator,
  });

  final Workspace workspace;
  final ModelLibrary library;
  final CloudAccounts accounts;
  final Samples samples;
  final TextGenerator generator;

  @override
  State<PaletteApp> createState() => _PaletteAppState();
}

class _PaletteAppState extends State<PaletteApp> {
  late final AppLifecycleListener _lifecycle;
  late final String _systemPrompt = blueprintSystemPrompt(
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
    library: widget.library,
    accounts: widget.accounts,
    samples: widget.samples,
    releaseModel: widget.generator.release,
    createBuilder: (editing) => AppBuilder(
      generator: widget.generator,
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
