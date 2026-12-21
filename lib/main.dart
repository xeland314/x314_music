import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop/desktop_native.dart';
import 'desktop/mpv_audio.dart';
import 'desktop/shortcuts.dart';
import 'library.dart';
import 'native.dart';
import 'player.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final desktop = Platform.isLinux || Platform.isWindows;
  if (desktop) {
    try {
      MpvAudio.register();
    } catch (e) {
      debugPrint('No se pudo cargar libmpv: $e');
      runApp(const _MissingMpv());
      return;
    }
  }
  final native = desktop ? DesktopNative() : Native();
  final prefs = await SharedPreferences.getInstance();
  final library = Library(prefs, native);
  final player = await _startPlayer(
    () => MusicPlayer(prefs, library, native),
    desktop: desktop,
  );
  runApp(MusicApp(library: library, player: player));
  await player.init();
  if (desktop) {
    // Vive tanto como la app.
    AppLifecycleListener(
      onExitRequested: () async {
        await player.saveSession();
        return AppExitResponse.exit;
      },
    );
  }
  unawaited(library.scan());
}

/// Conecta el reproductor con los controles del sistema.
Future<MusicPlayer> _startPlayer(
  MusicPlayer Function() create, {
  required bool desktop,
}) async {
  try {
    return await AudioService.init(
      builder: create,
      config: AudioServiceConfig(
        androidNotificationChannelId: 'com.xeland314.x314_music.playback',
        // En Linux es el nombre de la app en los controles multimedia.
        androidNotificationChannelName: desktop ? 'x314 music' : 'Reproducción',
        androidNotificationIcon: 'drawable/ic_notification',
        androidNotificationOngoing: true,
      ),
    );
  } catch (e) {
    if (!desktop) rethrow;
    // Sin D-Bus no hay teclas multimedia, pero la música suena igual.
    debugPrint('Sin controles del sistema: $e');
    return create();
  }
}

class MusicApp extends StatelessWidget {
  const MusicApp({super.key, required this.library, required this.player});

  static final _navigator = GlobalKey<NavigatorState>();

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'x314 music',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    navigatorKey: _navigator,
    builder: (_, child) =>
        DesktopShortcuts(player: player, navigator: _navigator, child: child!),
    home: HomePage(library: library, player: player),
  );
}

class _MissingMpv extends StatelessWidget {
  const _MissingMpv();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'x314 music',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: SelectableText(
            Platform.isWindows
                ? 'Falta libmpv-2.dll junto al programa. Vuelve a extraer el '
                      'ZIP completo.'
                : 'Falta libmpv, que reproduce el audio. Instálala y vuelve a '
                      'abrir la app:\n\nsudo apt install libmpv2',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}
