import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../runtime/workspace.dart';
import 'builder_page.dart';
import 'links_page.dart';
import 'look.dart';
import 'mini_app_view.dart';
import 'scope.dart';

/// A saved mini app in use.
class AppPage extends StatefulWidget {
  const AppPage(this.appId, {super.key});

  final String appId;

  @override
  State<AppPage> createState() => _AppPageState();
}

enum _MenuItem { edit, reset, delete }

class _AppPageState extends State<AppPage> {
  /// The page has its own messenger, so that what a mini app says does not
  /// stay on screen, over other controls, after the user leaves the page.
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<WorkspaceNotice>? _notices;
  late Workspace _workspace;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _workspace = PaletteScope.of(context).workspace;
    _notices ??= _workspace.notices.listen(_show);
  }

  @override
  void dispose() {
    _notices?.cancel();
    super.dispose();
  }

  void _show(WorkspaceNotice notice) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    switch (notice) {
      case MessageNotice(:final text, :final appId):
        // A linked app that is not on screen says who it is.
        final other = appId == widget.appId ? null : _workspace.app(appId);
        final messenger = _messenger.currentState;
        if (messenger == null) return;
        showNoticeIn(messenger, other == null ? text : '${other.name}: $text');
      case OpenAppNotice(:final target):
        _open(AppPage(target));
    }
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _choose(_MenuItem item) async {
    switch (item) {
      case _MenuItem.edit:
        _open(BuilderPage(editing: _workspace.app(widget.appId)));
      case _MenuItem.reset:
        final yes = await confirm(
          context,
          title: 'データをリセットしますか？',
          message: '入力した内容が消え、作ったときの状態に戻ります。',
          action: 'リセット',
        );
        if (yes) _workspace.resetData(widget.appId);
      case _MenuItem.delete:
        final yes = await confirm(
          context,
          title: 'アプリを削除しますか？',
          message: '入力した内容と、ほかのアプリとの連携も消えます。元には戻せません。',
          action: '削除',
        );
        if (!yes || !mounted) return;
        Navigator.pop(context);
        _workspace.deleteApp(widget.appId);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _workspace,
    builder: (context, _) {
      final app = _workspace.app(widget.appId);
      // Deleted: the page is on its way out.
      if (app == null) return const Scaffold();
      final links = _workspace.linksOf(app.id).length;
      return ScaffoldMessenger(
        key: _messenger,
        child: Scaffold(
          appBar: AppBar(
            title: Text(app.name),
            actions: [
              IconButton(
                tooltip: '連携',
                icon: Badge(
                  isLabelVisible: links > 0,
                  label: Text('$links'),
                  child: const Icon(Icons.hub_outlined),
                ),
                onPressed: () => _open(LinksPage(appId: app.id)),
              ),
              PopupMenuButton<_MenuItem>(
                tooltip: 'メニュー',
                onSelected: _choose,
                itemBuilder: (context) => const [
                  PopupMenuItem(value: _MenuItem.edit, child: Text('AI で変更する')),
                  PopupMenuItem(
                    value: _MenuItem.reset,
                    child: Text('データをリセット'),
                  ),
                  PopupMenuItem(value: _MenuItem.delete, child: Text('削除')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: MiniAppView(_workspace.runtime(app.id)),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
