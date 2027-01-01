import 'package:material_ui/material_ui.dart';

import '../genui/app_builder.dart';
import '../model/mini_app.dart';
import '../runtime/mini_app_runtime.dart';
import '../runtime/workspace.dart';
import 'app_page.dart';
import 'look.dart';
import 'mini_app_view.dart';
import 'scope.dart';
import 'settings_page.dart';

/// Where the user describes an app, tries what comes of it, asks for changes
/// and saves it.
class BuilderPage extends StatefulWidget {
  const BuilderPage({super.key, this.editing});

  /// The app to change, or null to make a new one.
  final MiniApp? editing;

  @override
  State<BuilderPage> createState() => _BuilderPageState();
}

class _BuilderPageState extends State<BuilderPage> implements RuntimeHost {
  static const _ideas = [
    '水を飲んだ回数を記録して、1日の目標までの進み具合を見たい',
    '割り勘を計算したい。人数と金額を入れたら、1人分が出るように',
    '旅行の持ち物チェックリスト。種類ごとに分けて残りの数も見たい',
  ];

  final _input = TextEditingController();
  AppBuilder? _builder;
  VoidCallback? _releaseModel;
  BuildProgress? _progress;
  String _error = '';
  BuiltApp? _built;
  MiniAppRuntime? _preview;
  Set<ProposedLink> _accepted = {};

  bool get _busy => _progress != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _releaseModel = PaletteScope.of(context).releaseModel;
  }

  @override
  void dispose() {
    _input.dispose();
    _builder?.dispose();
    _releaseModel?.call();
    _preview?.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    final builder = _builder ??= PaletteScope.of(context)
        .createBuilder(_preview?.app ?? widget.editing);
    FocusScope.of(context).unfocus();
    setState(() {
      _progress = const BuildProgress();
      _error = '';
    });
    try {
      final result = await builder.request(
        text,
        onProgress: (progress) {
          if (mounted && _builder == builder) {
            setState(() => _progress = progress);
          }
        },
      );
      if (!mounted || _builder != builder) return;
      setState(() {
        _input.clear();
        _show(result);
      });
    } on Object catch (error) {
      if (!mounted || _builder != builder) return;
      // The text stays in the field, to be sent again.
      setState(() => _error = '$error');
    } finally {
      if (mounted && _builder == builder) setState(() => _progress = null);
    }
  }

  void _show(BuiltApp built) {
    final previous = _preview;
    _built = built;
    _accepted = built.links.toSet();
    _preview = MiniAppRuntime(
      app: MiniApp(
        id: widget.editing?.id ?? 'preview',
        manifest: built.manifest,
      ),
      host: this,
    );
    // The widgets let go of the previous preview in the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
  }

  void _cancel() {
    _builder?.dispose();
    setState(() {
      // A cancelled builder cannot be used again. The next one starts from the
      // app in the preview if there is one.
      _builder = null;
      _progress = null;
    });
  }

  void _save() {
    final workspace = PaletteScope.of(context).workspace;
    final manifest = _built!.manifest;
    final editing = widget.editing;
    final navigator = Navigator.of(context);
    if (editing != null) {
      final removed = workspace.updateApp(editing.id, manifest);
      _connect(workspace, editing.id);
      showNotice(
        context,
        removed == 0 ? '変更を保存しました' : '変更を保存しました。使えなくなった連携を$removed件解除しました',
      );
      navigator.pop();
    } else {
      final app = workspace.addApp(manifest);
      _connect(workspace, app.id);
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => AppPage(app.id)),
      );
    }
  }

  void _connect(Workspace workspace, String appId) {
    for (final link in _accepted) {
      workspace.connect(
        fromApp: link.fromApp ?? appId,
        output: link.output,
        toApp: link.toApp ?? appId,
        input: link.input,
      );
    }
  }

  // --- RuntimeHost: the preview is not linked to anything yet --------------

  @override
  void onDataChanged(MiniAppRuntime runtime) {}

  @override
  void onEmit(MiniAppRuntime runtime, Port output, Object? value) =>
      showNotice(context, '保存してつなぐと、ここで「${output.label}」が送られます');

  @override
  void onOpenLinked(MiniAppRuntime runtime, Port output) =>
      showNotice(context, '保存してつなぐと、ここで相手のアプリが開きます');

  @override
  void onMessage(MiniAppRuntime runtime, String message) =>
      showNotice(context, message);

  @override
  Widget build(BuildContext context) {
    final PaletteScope(:library, :accounts) = PaletteScope.of(context);
    final editing = widget.editing;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing == null ? 'アプリを作る' : '${editing.name}を変更'),
        actions: [
          if (_built != null && !_busy)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(onPressed: _save, child: const Text('保存')),
            ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([library, accounts]),
          builder: (context, _) =>
              library.selected != null ||
                  accounts.selected != null ||
                  _busy ||
                  _built != null
              ? Column(
                  children: [
                    Expanded(child: _body(context)),
                    _composer(context),
                  ],
                )
              : const _NeedsModel(),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final preview = _preview;
    final progress = _progress;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (progress != null)
                _Working(
                  progress,
                  onDevice: PaletteScope.of(context).accounts.selected == null,
                  onCancel: _cancel,
                )
              else if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(_error, style: TextStyle(color: scheme.error)),
                ),
              if (preview != null) ...[
                if (!_busy) ..._linkChoices(context),
                Row(
                  children: [
                    AppBadge(preview.app, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(preview.app.name, style: text.titleMedium),
                    ),
                    Text('お試し表示', style: text.bodySmall),
                  ],
                ),
                const SizedBox(height: 12),
                IgnorePointer(
                  ignoring: _busy,
                  child: Opacity(
                    opacity: _busy ? 0.5 : 1,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        border: Border.all(color: scheme.outlineVariant),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: MiniAppView(preview),
                    ),
                  ),
                ),
              ] else if (!_busy) ...[
                Text(
                  widget.editing == null ? 'どんなアプリがほしいですか？' : 'どこを変えますか？',
                  style: text.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  widget.editing == null
                      ? 'やりたいことを、ふだんの言葉で書いてください。「家計簿とつないで」のように、ほかのアプリとの連携も頼めます。'
                      : '入力済みのデータは、変更後もできるだけ引き継がれます。',
                ),
                if (widget.editing == null) ...[
                  const SizedBox(height: 20),
                  for (final idea in _ideas)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.north_west_rounded),
                      title: Text(idea),
                      onTap: () => _input.text = idea,
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _linkChoices(BuildContext context) {
    final built = _built;
    if (built == null || built.links.isEmpty) return const [];
    final workspace = PaletteScope.of(context).workspace;
    final self = _preview!.app;
    return [
      Text('保存するときにつなぐ', style: Theme.of(context).textTheme.titleSmall),
      for (final link in built.links)
        if ((
              link.fromApp == null ? self : workspace.app(link.fromApp!),
              link.toApp == null ? self : workspace.app(link.toApp!),
            )
            case (final MiniApp from, final MiniApp to))
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _accepted.contains(link),
            title: Text('${from.name} → ${to.name}'),
            subtitle: Text(
              '「${from.output(link.output)!.label}」を'
              '「${to.input(link.input)!.label}」へ',
            ),
            onChanged: (on) => setState(
              () => on! ? _accepted.add(link) : _accepted.remove(link),
            ),
          ),
      const SizedBox(height: 16),
    ];
  }

  Widget _composer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 576),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                enabled: !_busy,
                minLines: 1,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: _preview == null && widget.editing == null
                      ? '例: 読んだ本の感想を残したい'
                      : '例: 合計を大きく表示して',
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton.filled(
              tooltip: '送信',
              onPressed: _busy ? null : _send,
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Working extends StatelessWidget {
  const _Working(
    this.progress, {
    required this.onDevice,
    required this.onCancel,
  });

  final BuildProgress progress;
  final bool onDevice;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final label = switch (progress) {
      BuildProgress(fixing: true) => '動きを確かめて、直しています',
      BuildProgress(:final name?, :final blocks) when blocks > 0 =>
        '「$name」を組み立てています（部品 $blocks 個）',
      BuildProgress(:final name?) => '「$name」を考えています',
      _ when onDevice => 'AI が考えています。はじめの 1 回は時間がかかります',
      _ => 'AI が考えています',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Semantics(liveRegion: true, child: Text(label))),
              TextButton(onPressed: onCancel, child: const Text('中止')),
            ],
          ),
          const SizedBox(height: 4),
          const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _NeedsModel extends StatelessWidget {
  const _NeedsModel();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            PaletteScope.of(context).library.supported
                ? 'アプリを作る AI を選んでください。この端末の中だけで動く AI をダウンロードするか、'
                      'お持ちの API キーでクラウドの AI を使えます。'
                : 'アプリを作る AI を選んでください。ブラウザ版では、お持ちの API キーでクラウドの AI を使えます。',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
            ),
            child: const Text('AI を選ぶ'),
          ),
        ],
      ),
    ),
  );
}
