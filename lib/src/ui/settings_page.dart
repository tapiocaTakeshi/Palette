import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../llm/cloud_provider.dart';
import '../llm/local_model.dart';
import '../llm/model_library.dart';
import 'cloud_page.dart';
import 'find_model_page.dart';
import 'look.dart';
import 'scope.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final scope = PaletteScope.of(context);
    final PaletteScope(:library, :accounts) = scope;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([library, accounts]),
            builder: (context, _) => RadioGroup<Object>(
              groupValue: accounts.selected?.provider ?? library.selected?.id,
              onChanged: (choice) {
                if (choice is CloudProvider) {
                  accounts.select(choice);
                } else {
                  accounts.select(null);
                  library.select(
                    library.models.firstWhere((model) => model.id == choice),
                  );
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('この端末の中で動く AI', style: text.titleMedium),
                  const SizedBox(height: 8),
                  if (!library.supported)
                    const Text('ブラウザ版では使えません。スマートフォン版をお使いください。')
                  else ...[
                    const Text(
                      '依頼の内容が外に送られることはなく、ダウンロードしたあとは電波がなくても使えます。'
                      '大きいモデルほど賢く、そのぶん時間とメモリを使います。',
                    ),
                    const SizedBox(height: 8),
                    for (final model in library.models)
                      _ModelTile(library, model, key: ValueKey(model.id)),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () => _open(context, const FindModelPage()),
                        icon: const Icon(Icons.search_rounded),
                        label: const Text('ほかのモデルを探す'),
                      ),
                    ),
                  ],
                  const Divider(height: 56),
                  Text('クラウドの AI', style: text.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'お持ちの API キーで使います。利用料はキーの持ち主にかかります。'
                    '作成や変更の依頼文、変更するアプリの設計、連携を頼んだときはほかのアプリの名前が、'
                    '選んだサービスに送られます。アプリに入力した記録は送られません。',
                  ),
                  const SizedBox(height: 8),
                  for (final provider in CloudProvider.values)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<Object>(
                        value: provider,
                        enabled: accounts[provider] != null,
                      ),
                      title: Text(provider.label),
                      subtitle: Text(accounts[provider]?.model ?? '未設定'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _open(context, CloudPage(provider)),
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 56),
          Text('サンプル', style: text.titleMedium),
          const SizedBox(height: 8),
          const Text('買い物リスト、家計簿、集中タイマー、がんばりログを、連携した状態で追加します。'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () {
                scope.samples.addTo(scope.workspace);
                showNotice(context, 'サンプルを追加しました');
              },
              child: const Text('サンプルを追加'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  const _ModelTile(this.library, this.model, {super.key});

  final ModelLibrary library;
  final LocalModel model;

  Future<void> _delete(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${model.name}を削除しますか？'),
        content: Text('${model.size}空きます。また使うときは、もう一度ダウンロードします。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (sure ?? false) await library.delete(model);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final present = library.isPresent(model);
    final downloading = library.isDownloading(model);
    final progress = library.progress(model);
    final error = library.error(model);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Radio<Object>(value: model.id, enabled: present),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(model.name, style: theme.textTheme.titleSmall),
                  if (model.note.isNotEmpty) Text(model.note),
                  Text(
                    '${model.size}・メモリ ${model.memory} GB 以上の端末向け',
                    style: theme.textTheme.bodySmall,
                  ),
                  InkWell(
                    onTap: () => launchUrl(model.page),
                    child: Text(
                      model.license.isEmpty
                          ? '配布元を見る'
                          : '配布元を見る（ライセンス: ${model.license}）',
                      style: theme.textTheme.bodySmall?.copyWith(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  if (downloading) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: progress),
                    const SizedBox(height: 4),
                    Text(
                      '${progress == null ? '' : '${(progress * 100).floor()}%　'}'
                      '終わるまでアプリを開いたままにしてください',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (error != null)
                    Text(
                      error,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (downloading)
            IconButton(
              tooltip: '${model.name}のダウンロードを中止',
              onPressed: () => library.cancel(model),
              icon: const Icon(Icons.close_rounded),
            )
          else if (present || library.isAdded(model) || error != null)
            IconButton(
              tooltip: '${model.name}を削除',
              onPressed: () => _delete(context),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          if (!downloading && !present)
            IconButton(
              tooltip: '${model.name}をダウンロード',
              onPressed: () => library.download(model),
              icon: const Icon(Icons.download_rounded),
            ),
        ],
      ),
    );
  }
}
