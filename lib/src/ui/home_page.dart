import 'package:material_ui/material_ui.dart';

import '../model/mini_app.dart';
import 'app_page.dart';
import 'builder_page.dart';
import 'links_page.dart';
import 'look.dart';
import 'scope.dart';
import 'settings_page.dart';

/// The user's mini apps.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = PaletteScope.of(context);
    final workspace = scope.workspace;
    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Palette'),
        actions: [
          IconButton(
            tooltip: '連携',
            icon: const Icon(Icons.hub_outlined),
            onPressed: () => open(const LinksPage()),
          ),
          IconButton(
            tooltip: '設定',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => open(const SettingsPage()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.brush_rounded),
        label: const Text('アプリを作る'),
        onPressed: () => open(const BuilderPage()),
      ),
      body: ListenableBuilder(
        listenable: workspace,
        builder: (context, _) {
          if (workspace.apps.isEmpty && workspace.unreadableCount == 0) {
            return _Empty(onAddSamples: () => scope.samples.addTo(workspace));
          }
          return CustomScrollView(
            slivers: [
              if (workspace.unreadableCount > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '${workspace.unreadableCount}個のアプリを読み込めませんでした。データは残っています。',
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 172,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: workspace.apps.length,
                  itemBuilder: (context, i) {
                    final app = workspace.apps[i];
                    return _AppTile(
                      key: ValueKey(app.id),
                      app: app,
                      links: workspace.linksOf(app.id).length,
                      onTap: () => open(AppPage(app.id)),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({
    super.key,
    required this.app,
    required this.links,
    required this.onTap,
  });

  final MiniApp app;
  final int links;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = paletteTheme(
      Theme.of(context).brightness,
      paint: paintOf(app.color),
    );
    final ink = theme.colorScheme.onPrimaryContainer;
    return Material(
      color: theme.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  AppBadge(app),
                  if (links > 0)
                    Semantics(
                      label: '$links件の連携',
                      excludeSemantics: true,
                      child: Row(
                        children: [
                          Icon(Icons.hub_outlined, size: 16, color: ink),
                          const SizedBox(width: 4),
                          Text('$links', style: TextStyle(color: ink)),
                        ],
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                app.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                app.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAddSamples});

  final VoidCallback onAddSamples;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 32, 32, 96),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Image.asset(
                'assets/icon/palette.png',
                width: 96,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 24),
              Text('ほしいアプリを、\n言葉で作る。', style: text.headlineMedium),
              const SizedBox(height: 12),
              Text(
                '作りたいものを書くと、すぐに使える小さなアプリになります。'
                '保存したアプリは、ほかのアプリとつなげて使えます。',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                onPressed: onAddSamples,
                child: const Text('サンプルを入れて試す'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
