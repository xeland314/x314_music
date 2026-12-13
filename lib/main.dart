import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'native.dart';
import 'player.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final native = Native();
  final prefs = await SharedPreferences.getInstance();
  final library = Library(prefs, native);
  final player = await AudioService.init(
    builder: () => MusicPlayer(prefs, library, native),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.xeland314.x314_music.playback',
      androidNotificationChannelName: 'Reproducción',
      androidNotificationIcon: 'drawable/ic_notification',
      androidNotificationOngoing: true,
    ),
  );
  runApp(MusicApp(library: library, player: player));
  await player.init();
  unawaited(library.scan());
}

class MusicApp extends StatelessWidget {
  const MusicApp({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'x314 music',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: HomePage(library: library, player: player),
  );
}
