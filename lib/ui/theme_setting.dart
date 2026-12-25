import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema elegido, que se recuerda. Sin elegir ninguno, es el oscuro.
class ThemeSetting extends ValueNotifier<ThemeMode> {
  ThemeSetting(this._prefs)
    : super(
        ThemeMode.values.asNameMap()[_prefs.getString(_key)] ?? ThemeMode.dark,
      );

  static const _key = 'theme';

  final SharedPreferences _prefs;

  @override
  set value(ThemeMode mode) {
    super.value = mode;
    unawaited(_prefs.setString(_key, mode.name));
  }
}

Future<void> chooseTheme(BuildContext context, ThemeSetting setting) async {
  final chosen = await showDialog<ThemeMode>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Tema'),
      children: [
        RadioGroup<ThemeMode>(
          groupValue: setting.value,
          onChanged: (mode) => Navigator.of(context).pop(mode),
          child: const Column(
            children: [
              RadioListTile(
                value: ThemeMode.system,
                title: Text('Sistema'),
                subtitle: Text('Como el resto del dispositivo'),
              ),
              RadioListTile(value: ThemeMode.light, title: Text('Claro')),
              RadioListTile(value: ThemeMode.dark, title: Text('Oscuro')),
            ],
          ),
        ),
      ],
    ),
  );
  if (chosen != null) setting.value = chosen;
}
