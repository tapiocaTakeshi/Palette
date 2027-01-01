import 'package:material_ui/material_ui.dart';

import '../model/app_link.dart';
import '../model/mini_app.dart';
import '../runtime/workspace.dart';
import 'look.dart';
import 'scope.dart';

typedef _End = ({MiniApp app, Port port});

/// Links an output of one app to an input of another.
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key, this.appId});

  /// Offers only links that involve this app, or any if null.
  final String? appId;

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  _End? _from;
  _End? _to;
  Map<String, String> _mapping = {};

  /// Whether the pair can be linked and is one this page offers.
  bool _offers(_End from, _End to) =>
      from.app.id != to.app.id &&
      (widget.appId == null ||
          from.app.id == widget.appId ||
          to.app.id == widget.appId) &&
      canLink(from.port, to.port);

  void _save(Workspace workspace) {
    workspace.connect(
      fromApp: _from!.app.id,
      output: _from!.port.name,
      toApp: _to!.app.id,
      input: _to!.port.name,
      mapping: _mapping,
    );
    showNotice(context, 'つなぎました');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final workspace = PaletteScope.of(context).workspace;
    final inputs = <_End>[
      for (final app in workspace.apps)
        for (final port in app.inputs) (app: app, port: port),
    ];
    final outputs = <_End>[
      for (final app in workspace.apps)
        for (final port in app.outputs)
          if (inputs.any((to) => _offers((app: app, port: port), to)))
            (app: app, port: port),
    ];
    final from = _from;
    final to = _to;
    return Scaffold(
      appBar: AppBar(title: const Text('アプリをつなぐ')),
      body: outputs.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Text(
                  'つなげられる組み合わせがありません。\n「AI で変更する」から、送りたい内容や受け取りたい内容を伝えると、つなげられるようになります。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _Heading('どのアプリの、何を'),
                _EndPicker(
                  ends: outputs,
                  selected: from,
                  onSelected: (end) => setState(() {
                    _from = end;
                    _to = null;
                  }),
                ),
                if (from != null) ...[
                  const SizedBox(height: 24),
                  const _Heading('どこへ'),
                  _EndPicker(
                    ends: [
                      for (final end in inputs)
                        if (_offers(from, end)) end,
                    ],
                    selected: to,
                    onSelected: (end) => setState(() {
                      _to = end;
                      _mapping = {...suggestMapping(from.port, end.port)!};
                    }),
                  ),
                ],
                if (from != null && to != null) ...[
                  if (to.port.fields.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    const _Heading('項目の対応'),
                    for (final field in to.port.fields.keys)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey((from.port, to.port, field)),
                          initialValue: _mapping[field],
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: '$field に入れるもの',
                          ),
                          items: [
                            const DropdownMenuItem(child: Text('なし')),
                            for (final source in sourcesFor(
                              from.port,
                              to.port,
                              field,
                            ))
                              DropdownMenuItem(
                                value: source,
                                child: Text(source),
                              ),
                          ],
                          onChanged: (source) => setState(() {
                            if (source == null) {
                              _mapping.remove(field);
                            } else {
                              _mapping[field] = source;
                            }
                          }),
                        ),
                      ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: to.port.fields.isNotEmpty && _mapping.isEmpty
                        ? null
                        : () => _save(workspace),
                    child: const Text('つなぐ'),
                  ),
                ],
              ],
            ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _EndPicker extends StatelessWidget {
  const _EndPicker({
    required this.ends,
    required this.selected,
    required this.onSelected,
  });

  final List<_End> ends;
  final _End? selected;
  final ValueChanged<_End> onSelected;

  @override
  Widget build(BuildContext context) => RadioGroup<_End>(
    groupValue: selected,
    onChanged: (end) {
      if (end != null) onSelected(end);
    },
    child: Column(
      children: [
        for (final end in ends)
          RadioListTile<_End>(
            value: end,
            secondary: AppBadge(end.app, size: 32),
            title: Text(end.port.label),
            subtitle: Text(end.app.name),
            contentPadding: EdgeInsets.zero,
          ),
      ],
    ),
  );
}
