import 'package:material_ui/material_ui.dart';

import '../model/app_link.dart';
import '../model/mini_app.dart';
import '../runtime/workspace.dart';
import 'connect_page.dart';
import 'look.dart';
import 'scope.dart';

/// The links between apps: all of them, or those of one app.
class LinksPage extends StatelessWidget {
  const LinksPage({super.key, this.appId});

  final String? appId;

  @override
  Widget build(BuildContext context) {
    final workspace = PaletteScope.of(context).workspace;
    return ListenableBuilder(
      listenable: workspace,
      builder: (context, _) {
        final id = appId;
        final app = id == null ? null : workspace.app(id);
        final links = (id == null ? workspace.links : workspace.linksOf(id))
            .toList();
        return Scaffold(
          appBar: AppBar(title: Text(app == null ? '連携' : '${app.name}の連携')),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_link_rounded),
            label: const Text('アプリをつなぐ'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => ConnectPage(appId: id)),
            ),
          ),
          body: links.isEmpty
              ? const _NoLinks()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    for (final link in links)
                      _LinkTile(
                        key: ValueKey(link.id),
                        link: link,
                        workspace: workspace,
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _NoLinks extends StatelessWidget {
  const _NoLinks();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.fromLTRB(40, 0, 40, 96),
      child: Text(
        'まだ連携はありません。\nたとえば「買い物リストで買ったもの」を「家計簿の支出」へ自動で送れます。',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _LinkTile extends StatelessWidget {
  const _LinkTile({super.key, required this.link, required this.workspace});

  final AppLink link;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final from = workspace.app(link.fromApp);
    final to = workspace.app(link.toApp);
    final output = workspace.outputOf(link);
    final input = workspace.inputOf(link);
    if (from == null || to == null || output == null || input == null) {
      return const ListTile(title: Text('読み込めないアプリとの連携'));
    }
    final text = Theme.of(context).textTheme;
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _PortLine(app: from, port: output),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.arrow_downward_rounded, size: 20),
                        const SizedBox(width: 16),
                        Text(
                          output.kind == PortKind.event
                              ? '起きるたびに送る'
                              : 'いつも同じ値にする',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  _PortLine(app: to, port: input),
                ],
              ),
            ),
            IconButton(
              tooltip: '連携を解除',
              icon: const Icon(Icons.link_off_rounded),
              onPressed: () {
                workspace.disconnect(link.id);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text('連携を解除しました'),
                      action: SnackBarAction(
                        label: '元に戻す',
                        onPressed: () => workspace.connect(
                          fromApp: link.fromApp,
                          output: link.output,
                          toApp: link.toApp,
                          input: link.input,
                          mapping: link.mapping,
                        ),
                      ),
                    ),
                  );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PortLine extends StatelessWidget {
  const _PortLine({required this.app, required this.port});

  final MiniApp app;
  final Port port;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        AppBadge(app, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(app.name, style: text.bodySmall),
              Text(port.label, style: text.titleSmall),
            ],
          ),
        ),
      ],
    );
  }
}
