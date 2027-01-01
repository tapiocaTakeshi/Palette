import 'dart:math' as math;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:json_schema_builder/json_schema_builder.dart'
    hide ValidationResult;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const String paletteCatalogId = 'palette:mini_app/v1';

/// The components and functions a mini app can use: the A2UI basic catalog
/// without its media players, and a progress bar and a bar chart.
final CatalogImplementation paletteCatalog =
    basicCatalog(
      locale: 'ja-JP',
      openUrl: (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    ).derive(
      catalogId: paletteCatalogId,
      components: [
        for (final component in BasicComponents.all)
          if (component.name != 'Video' && component.name != 'AudioPlayer')
            component.name,
      ],
      addComponents: [_progressBar, _barChart],
    );

final _progressBar = ComponentImplementation(
  name: 'ProgressBar',
  schema: Schema.object(
    description: 'A horizontal bar showing how much of max value fills.',
    properties: {
      'label': CommonSchemasV1.dynamicString,
      'value': CommonSchemasV1.dynamicNumber,
      'max': CommonSchemasV1.dynamicNumber,
    },
    required: ['value'],
  ),
  builder: (context, node, props, buildChild) {
    final value = props.number('value') ?? 0;
    final max = props.number('max') ?? 1;
    final fraction = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    final label = props.string('label');
    return LimitedBox(
      maxWidth: MediaQuery.sizeOf(context).width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null && label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
          LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            semanticsLabel: label,
          ),
        ],
      ),
    );
  },
);

final _barChart = ComponentImplementation(
  name: 'BarChart',
  schema: Schema.object(
    description:
        'Horizontal bars comparing one measure between items, each with its '
        'name and value. data is a list of {"label": text, "value": number}, '
        'normally bound to a computed path.',
    properties: {
      'title': CommonSchemasV1.dynamicString,
      'data': CommonSchemasV1.dynamicValue,
      'unit': Schema.string(
        description: 'Shown after each value, such as 円 or 分.',
      ),
    },
    required: ['data'],
  ),
  builder: (context, node, props, buildChild) => _BarChart(
    title: props.string('title'),
    unit: props.string('unit') ?? '',
    bars: [
      for (final item in props.list('data'))
        if (item is Map)
          (
            label: ComponentProps.asString(item['label']) ?? '',
            value: ComponentProps.asNumber(item['value']) ?? 0,
          ),
    ],
  ),
);

/// One series of horizontal bars. Every bar is labelled with its name and
/// value, so nothing has to be read off the bar's length or colour alone.
class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.title,
    required this.unit,
    required this.bars,
  });

  final String? title;
  final String unit;
  final List<({String label, double value})> bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final largest = bars.fold<double>(0, (a, b) => math.max(a, b.value));
    return LimitedBox(
      maxWidth: MediaQuery.sizeOf(context).width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title? when title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(title, style: theme.textTheme.titleSmall),
            ),
          if (bars.isEmpty)
            Text('まだデータがありません', style: theme.textTheme.bodySmall),
          for (final bar in bars)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          bar.label,
                          style: theme.textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${_grouped(bar.value)}$unit',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: largest <= 0
                          ? 0
                          : (bar.value / largest).clamp(0.0, 1.0),
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius:
                              const BorderRadiusDirectional.horizontal(
                                end: Radius.circular(4),
                              ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _grouped(double value) {
    final text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return text.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d)(?=\.|$))'),
      (_) => ',',
    );
  }
}
