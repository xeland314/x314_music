import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:x314_music/ui/theme.dart';
import 'package:x314_music/ui/theme_setting.dart';

double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
  return x > y ? x / y : y / x;
}

void main() {
  testWidgets('el tema se elige, se aplica y se recuerda', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final setting = ThemeSetting(prefs);
    expect(setting.value, ThemeMode.dark);

    late BuildContext page;
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: setting,
        builder: (_, mode, _) => MaterialApp(
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: mode,
          home: Builder(
            builder: (context) {
              page = context;
              return TextButton(
                onPressed: () => chooseTheme(context, setting),
                child: const Text('abrir'),
              );
            },
          ),
        ),
      ),
    );
    expect(Theme.of(page).brightness, Brightness.dark);

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claro'));
    await tester.pumpAndSettle();
    expect(find.text('Tema'), findsNothing);
    expect(Theme.of(page).brightness, Brightness.light);
    expect(ThemeSetting(prefs).value, ThemeMode.light);
  });

  for (final brightness in Brightness.values) {
    test('los colores se leen sobre el fondo: ${brightness.name}', () {
      final colors = buildTheme(brightness).colorScheme;
      for (final back in [colors.surface, colors.surfaceContainerHigh]) {
        for (final front in [
          colors.onSurface,
          colors.onSurfaceVariant,
          colors.primary,
        ]) {
          expect(contrast(front, back), greaterThan(4.5));
        }
        expect(contrast(favoriteColor(brightness), back), greaterThan(3));
      }
      expect(contrast(colors.onPrimary, colors.primary), greaterThan(4.5));
    });
  }
}
