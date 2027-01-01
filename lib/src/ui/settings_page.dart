import 'package:material_ui/material_ui.dart';

import '../storage/app_settings.dart';
import 'look.dart';
import 'scope.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _apiKey = TextEditingController();
  String? _model;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_model != null) return;
    final settings = PaletteScope.of(context).settings;
    _apiKey.text = settings.apiKey;
    _model = settings.model;
  }

  @override
  void dispose() {
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await PaletteScope.of(context).settings
          .save(apiKey: _apiKey.text, model: _model!);
    } on Object catch (error) {
      if (mounted) showNotice(context, '保存できませんでした: $error');
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scope = PaletteScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('アプリ作成に使う AI', style: text.titleMedium),
          const SizedBox(height: 16),
          TextField(
            controller: _apiKey,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Claude API キー',
              hintText: 'sk-ant-...',
              helperText:
                  'platform.claude.com で発行できます。この端末にだけ保存され、利用料はキーの持ち主にかかります。',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            initialValue: _model,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'モデル'),
            items: [
              for (final MapEntry(key: id, value: name)
                  in builderModels.entries)
                DropdownMenuItem(value: id, child: Text(name)),
            ],
            onChanged: (model) => setState(() => _model = model),
          ),
          const SizedBox(height: 20),
          Text(
            'AI に送られるのは、作成や変更の依頼文、変更するアプリの定義、'
            'ほかのアプリの名前と連携できる項目です。アプリに入力した内容は送られません。',
            style: text.bodySmall,
          ),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _save, child: const Text('保存')),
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
