import 'package:material_ui/material_ui.dart';

import '../model/mini_app.dart';

/// The paint each app colour stands for.
const Map<String, Color> _paints = {
  'red': Color(0xFFD1495B),
  'orange': Color(0xFFE07A2F),
  'yellow': Color(0xFFD9A404),
  'green': Color(0xFF3F8F5B),
  'teal': Color(0xFF1F8A8C),
  'blue': Color(0xFF3A6EA5),
  'purple': Color(0xFF7A5BA6),
  'pink': Color(0xFFC75B8E),
};

const Map<String, IconData> _icons = {
  'apps': Icons.widgets_rounded,
  'cart': Icons.shopping_cart_rounded,
  'wallet': Icons.account_balance_wallet_rounded,
  'timer': Icons.timer_rounded,
  'chart': Icons.bar_chart_rounded,
  'check': Icons.check_circle_rounded,
  'calendar': Icons.calendar_month_rounded,
  'book': Icons.menu_book_rounded,
  'food': Icons.restaurant_rounded,
  'fitness': Icons.fitness_center_rounded,
  'heart': Icons.favorite_rounded,
  'travel': Icons.flight_rounded,
  'music': Icons.music_note_rounded,
  'idea': Icons.lightbulb_rounded,
  'home': Icons.home_rounded,
  'work': Icons.work_rounded,
  'pet': Icons.pets_rounded,
  'game': Icons.sports_esports_rounded,
  'weather': Icons.wb_sunny_rounded,
  'people': Icons.people_rounded,
  'note': Icons.edit_note_rounded,
  'calculator': Icons.calculate_rounded,
  'water': Icons.water_drop_rounded,
  'sleep': Icons.bedtime_rounded,
};

Color paintOf(String color) => _paints[color] ?? _paints['blue']!;

IconData iconOf(String icon) => _icons[icon] ?? _icons['apps']!;

ThemeData paletteTheme(Brightness brightness, {Color? paint}) {
  final scheme = paint == null
      ? ColorScheme.fromSeed(
          seedColor: const Color(0xFF55565B),
          brightness: brightness,
          dynamicSchemeVariant: DynamicSchemeVariant.neutral,
        )
      : ColorScheme.fromSeed(seedColor: paint, brightness: brightness);
  return ThemeData(
    colorScheme: scheme,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// An app's icon on its paint.
class AppBadge extends StatelessWidget {
  const AppBadge(this.app, {super.key, this.size = 40});

  final MiniApp app;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: paintOf(app.color),
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Icon(iconOf(app.icon), color: Colors.white, size: size * 0.55),
  );
}

/// Asks before something that cannot be undone.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Shows [message] in place of any shown before.
void showNotice(BuildContext context, String message) =>
    showNoticeIn(ScaffoldMessenger.of(context), message);

void showNoticeIn(ScaffoldMessengerState messenger, String message) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));
