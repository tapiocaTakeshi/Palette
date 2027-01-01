import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../llm/cloud.dart';
import '../llm/cloud_provider.dart';
import 'look.dart';
import 'scope.dart';

/// Where the user enters the API key for one service and picks a model.
class CloudPage extends StatefulWidget {
  const CloudPage(this.provider, {super.key});

  final CloudProvider provider;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  final _apiKey = TextEditingController();
  final _baseUrl = TextEditingController();
  late String _model = widget.provider.defaultModel;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final account = PaletteScope.of(context).accounts[widget.provider];
    _apiKey.text = account?.apiKey ?? '';
    _baseUrl.text = account?.baseUrl ?? widget.provider.baseUrl;
    _model = account?.model ?? _model;
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _baseUrl.dispose();
    super.dispose();
  }

  bool get _isOther => widget.provider == CloudProvider.other;

  /// What is entered, or null with a notice if something is missing.
  CloudAccount? _entered() {
    final apiKey = _apiKey.text.trim();
    final baseUrl = _baseUrl.text.trim();
    final url = Uri.tryParse(baseUrl);
    final problem = url == null || url.scheme != 'https' || url.host.isEmpty
        ? '接続先は https:// から始まる URL で入力してください'
        // A header cannot hold anything else.
        : !RegExp(r'^[\x21-\x7E]*$').hasMatch(apiKey)
        ? 'API キーに使えない文字が入っています'
        : apiKey.isEmpty && !_isOther
        ? 'API キーを入力してください'
        : null;
    if (problem != null) {
      showNotice(context, problem);
      return null;
    }
    return CloudAccount(
      provider: widget.provider,
      apiKey: apiKey,
      model: _model,
      baseUrl: baseUrl,
    );
  }

  Future<void> _chooseModel() async {
    final account = _entered();
    if (account == null) return;
    FocusScope.of(context).unfocus();
    final model = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Models(listCloudModels(account)),
    );
    if (model != null && mounted) setState(() => _model = model);
  }

  Future<void> _save() async {
    final account = _entered();
    if (account == null) return;
    if (_model.isEmpty) return showNotice(context, 'モデルを選んでください');
    try {
      await PaletteScope.of(context).accounts.put(account);
    } on Object catch (error) {
      if (mounted) showNotice(context, '保存できませんでした: $error');
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _remove() async {
    try {
      await PaletteScope.of(context).accounts.remove(widget.provider);
    } on Object catch (error) {
      if (mounted) showNotice(context, '削除できませんでした: $error');
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    return Scaffold(
      appBar: AppBar(title: Text(provider.label)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_isOther) ...[
            TextField(
              controller: _baseUrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: '接続先の URL',
                hintText: 'https://example.com/v1',
                helperText:
                    'OpenAI と同じ形式の API の、/chat/completions の手前までを入力します。',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 20),
          ],
          TextField(
            controller: _apiKey,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: _isOther ? 'API キー（不要なら空欄）' : 'API キー',
              helperText: 'この端末にだけ、暗号化して保存します。',
            ),
          ),
          if (provider.console.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => launchUrl(Uri.https(provider.console)),
                child: Text('API キーを発行する（${provider.console}）'),
              ),
            ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('モデル'),
            subtitle: Text(_model.isEmpty ? '選んでください' : _model),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _chooseModel,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              FilledButton(onPressed: _save, child: const Text('保存して使う')),
              const SizedBox(width: 12),
              if (PaletteScope.of(context).accounts[provider] != null)
                TextButton(onPressed: _remove, child: const Text('キーを削除')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Models extends StatefulWidget {
  const _Models(this.models);

  final Future<List<String>> models;

  @override
  State<_Models> createState() => _ModelsState();
}

class _ModelsState extends State<_Models> {
  String _filter = '';

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.8,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autocorrect: false,
              onChanged: (text) => setState(() => _filter = text.trim()),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                labelText: '絞り込み、またはモデル名を入力',
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder(
              future: widget.models,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final models = [
                  for (final model in snapshot.data ?? const <String>[])
                    if (model.toLowerCase().contains(_filter.toLowerCase()))
                      model,
                ];
                return ListView(
                  children: [
                    if (snapshot.hasError)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('${snapshot.error}'),
                      ),
                    for (final model in models)
                      ListTile(
                        title: Text(model),
                        onTap: () => Navigator.pop(context, model),
                      ),
                    // A service may not tell all of its models.
                    if (_filter.isNotEmpty && !models.contains(_filter))
                      ListTile(
                        leading: const Icon(Icons.edit_rounded),
                        title: Text('「$_filter」を使う'),
                        onTap: () => Navigator.pop(context, _filter),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
