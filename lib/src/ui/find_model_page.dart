import 'package:material_ui/material_ui.dart';

import '../llm/hub.dart';
import '../llm/local_model.dart';
import 'scope.dart';

/// Where the user looks for a model on Hugging Face and adds it.
class FindModelPage extends StatefulWidget {
  const FindModelPage({super.key, this.hub});

  /// For tests.
  final Hub? hub;

  @override
  State<FindModelPage> createState() => _FindModelPageState();
}

class _FindModelPageState extends State<FindModelPage> {
  late final Hub _hub = widget.hub ?? Hub();
  Future<List<String>>? _results;

  @override
  void dispose() {
    _hub.close();
    super.dispose();
  }

  void _search(String query) {
    if (query.trim().isEmpty) return;
    setState(() => _results = _hub.search(query.trim()));
  }

  Future<void> _choose(String repo) async {
    final model = await showModalBottomSheet<LocalModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Files(repo, _hub.files(repo)),
    );
    if (model == null || !mounted) return;
    PaletteScope.of(context).library.add(model);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('ほかのモデルを探す')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                labelText: 'モデルの名前',
                hintText: '例: qwen、llama、mistral',
                helperText:
                    'Hugging Face で公開されている GGUF 形式のモデルを探します。'
                    '動作を確かめていないので、うまく作れないこともあります。',
                helperMaxLines: 3,
              ),
            ),
          ),
          Expanded(
            child: _results == null
                ? const SizedBox()
                : _Loaded(
                    _results!,
                    empty: '見つかりませんでした。',
                    builder: (repos) => ListView(
                      children: [
                        for (final repo in repos)
                          ListTile(
                            title: Text(repo.split('/').last),
                            subtitle: Text(repo.split('/').first),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _choose(repo),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

class _Files extends StatelessWidget {
  const _Files(this.repo, this.files);

  final String repo;
  final Future<List<LocalModel>> files;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.7,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            '大きさを選ぶと、ダウンロードを始めます。迷ったら Q4_K_M がおすすめです。',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Expanded(
          child: _Loaded(
            files,
            empty: 'このアプリで使えるファイルがありません。',
            builder: (files) => ListView(
              children: [
                for (final file in files)
                  ListTile(
                    title: Text(file.name),
                    subtitle: Text(
                      '${file.size}・メモリ ${file.memory} GB 以上の端末向け',
                    ),
                    trailing: const Icon(Icons.download_rounded),
                    onTap: () => Navigator.pop(context, file),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Shows a list once it is there, and until then or otherwise why it is not.
class _Loaded<T> extends StatelessWidget {
  const _Loaded(this.future, {required this.empty, required this.builder});

  final Future<List<T>> future;
  final String empty;
  final Widget Function(List<T> items) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final items = snapshot.data ?? const [];
      if (items.isNotEmpty) return builder(items);
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          snapshot.hasError ? '${snapshot.error}' : empty,
          textAlign: TextAlign.center,
        ),
      );
    },
  );
}
