import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:x314_music/desktop/mpv_audio.dart';
import 'package:x314_music/library.dart';
import 'package:x314_music/lyrics.dart';
import 'package:x314_music/main.dart';
import 'package:x314_music/native.dart';
import 'package:x314_music/player.dart';
import 'package:x314_music/ui/theme.dart';

/// WAV mono de 8 kHz en silencio.
Uint8List silence(int seconds) {
  const rate = 8000;
  final size = rate * 2 * seconds;
  final header = ByteData(44);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      header.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + size, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, rate, Endian.little);
  header.setUint32(28, rate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  header.setUint32(40, size, Endian.little);
  return Uint8List.fromList([
    ...header.buffer.asUint8List(),
    ...Uint8List(size),
  ]);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isLinux || Platform.isWindows) MpvAudio.register();
  const channel = MethodChannel('x314/native');
  late Directory dir;
  late Map<String, int> files;

  setUp(() async {
    files = {
      'Rock/Banda   Uno.wav': 30,
      'Rock/Banda   Dos.wav': 30,
      'Anime/Opening.wav': 2,
    };
    dir = await Directory.systemTemp.createTemp('x314');
    for (final f in files.entries) {
      final file = File('${dir.path}/${f.key}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(silence(f.value));
    }
    await (await SharedPreferences.getInstance()).clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => switch (call.method) {
            'pickFolder' => 'content://prueba',
            'hasAccess' => true,
            'listAudio' => [
              for (final path in files.keys)
                {'path': path, 'uri': Uri.file('${dir.path}/$path').toString()},
            ],
            _ => null,
          },
        );
  });

  tearDown(() => dir.delete(recursive: true));

  Future<(Library, MusicPlayer)> open() async {
    final prefs = await SharedPreferences.getInstance();
    final native = Native();
    final library = Library(prefs, native);
    final player = MusicPlayer(prefs, library, native);
    await player.init();
    return (library, player);
  }

  Future<void> until(bool Function() ready) async {
    final limit = DateTime.now().add(const Duration(seconds: 15));
    while (!ready()) {
      if (DateTime.now().isAfter(limit)) fail('Tiempo agotado');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  testWidgets('elegir carpeta, abrir playlist, reproducir y marcar favorita', (
    tester,
  ) async {
    final (library, player) = await open();
    await tester.pumpWidget(MusicApp(library: library, player: player));
    await tester.tap(find.text('Elegir carpeta'));
    await tester.pumpAndSettle();
    expect(find.text('Rock'), findsOneWidget);
    expect(find.text('Anime'), findsOneWidget);

    await tester.tap(find.text('Rock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uno'));
    await until(() => player.playing && player.position > Duration.zero);
    expect(player.current.value, 'Rock/Banda   Uno.wav');

    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Añadir a favoritos').first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(library.favorites.songs, hasLength(1));
    await player.stop();
  });

  testWidgets('cola: siguiente, fin de lista y repetición', (_) async {
    final (library, player) = await open();
    await library.pickFolder();
    final rock = library.folders.firstWhere((p) => p.name == 'Rock');

    await player.playList(rock, shuffle: false);
    await until(() => player.playing);
    expect(player.current.value, rock.songs.first.path);
    await player.skipToNext();
    await until(() => player.current.value == rock.songs.last.path);

    // Al terminar la lista queda en pausa al principio.
    final anime = library.folders.firstWhere((p) => p.name == 'Anime');
    await player.playList(anime);
    await until(() => player.playing);
    await until(() => !player.playing);
    await until(() => player.position < const Duration(milliseconds: 500));

    // Repitiendo, sigue sonando más allá de su duración.
    await player.setRepeatMode(AudioServiceRepeatMode.all);
    await player.play();
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(player.playing, isTrue);
    await player.stop();
  });

  testWidgets('aleatorio: suena la canción que se muestra', (_) async {
    // La duración delata qué archivo está abierto de verdad.
    files = {for (var i = 1; i <= 8; i++) 'Mezcla/Pista   $i.wav': i + 10};
    for (final f in files.entries) {
      final file = File('${dir.path}/${f.key}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(silence(f.value));
    }
    final (library, player) = await open();
    await library.pickFolder();
    final mix = library.folders.single;
    await player.playList(mix, shuffle: true);
    final heard = <String>{};
    for (var i = 0; i < mix.songs.length; i++) {
      await until(
        () =>
            player.playing &&
            player.position > Duration.zero &&
            !heard.contains(player.current.value) &&
            player.duration?.inSeconds == files[player.current.value],
      );
      heard.add(player.current.value!);
      if (i < mix.songs.length - 1) await player.skipToNext();
    }
    expect(heard, files.keys.toSet());

    // Varios saltos seguidos, sin esperar a que abra cada canción.
    await player.setShuffleMode(AudioServiceShuffleMode.none);
    await player.playList(mix, start: mix.songs.first);
    await until(() => player.position > Duration.zero);
    for (var i = 0; i < 4; i++) {
      await player.skipToNext();
    }
    await until(
      () =>
          player.current.value == mix.songs[4].path &&
          player.position > Duration.zero &&
          player.duration?.inSeconds == files[mix.songs[4].path],
    );
    await player.stop();
  });

  testWidgets('la lista en curso se ve en su orden y permite saltar', (
    tester,
  ) async {
    files = {for (var i = 1; i <= 30; i++) 'Mezcla/Pista   $i.wav': 30};
    for (final f in files.entries) {
      final file = File('${dir.path}/${f.key}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(silence(f.value));
    }
    final (library, player) = await open();
    await library.pickFolder();
    final songs = library.folders.single.songs;
    await player.playList(
      library.folders.single,
      start: songs[20],
      shuffle: false,
    );
    await until(() => player.playing && player.position > Duration.zero);
    expect(player.queuePaths, [for (final s in songs) s.path]);

    await tester.pumpWidget(MusicApp(library: library, player: player));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(songs[20].title).last);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Lista · 21 de 30'));
    await tester.pump();
    await tester.tap(find.text('Lista · 21 de 30'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    // Se abre en la canción en curso, y tocar otra salta a ella.
    ListTile row(int i) =>
        tester.widget<ListTile>(find.byKey(ValueKey(songs[i].path)));
    expect(row(20).selected, isTrue);
    await tester.tap(find.byKey(ValueKey(songs[21].path)));
    await until(() => player.current.value == songs[21].path);
    await tester.pump(const Duration(milliseconds: 500));
    expect(row(21).selected, isTrue);

    // Al barajar, la cola empieza por la que suena y no pierde ninguna.
    await player.setShuffleMode(AudioServiceShuffleMode.all);
    final shuffled = player.queuePaths;
    expect(shuffled.first, songs[21].path);
    expect(shuffled.toSet(), files.keys.toSet());
    await player.playQueued(shuffled[5]);
    await until(() => player.current.value == shuffled[5]);
    await player.skipToNext();
    await until(() => player.current.value == shuffled[6]);
    expect(player.queuePaths, shuffled);
    await player.stop();
  });

  testWidgets('recuerda cola, canción, posición y modos', (_) async {
    final (library, player) = await open();
    await library.pickFolder();
    final rock = library.folders.firstWhere((p) => p.name == 'Rock');
    await player.setRepeatMode(AudioServiceRepeatMode.all);
    await player.playList(rock, start: rock.songs.last);
    await until(() => player.playing);
    await player.seek(const Duration(seconds: 12));
    await player.stop();

    final (_, reopened) = await open();
    expect(reopened.current.value, rock.songs.last.path);
    expect(reopened.position.inSeconds, inInclusiveRange(12, 13));
    expect(reopened.source.value, 'Rock');
    expect(reopened.loop, LoopMode.all);
    expect(reopened.playing, isFalse);
  });

  testWidgets('el temporizador pausa la música', (_) async {
    final (library, player) = await open();
    await library.pickFolder();
    await player.playList(library.folders.last);
    await until(() => player.playing);
    player.setSleep(const Duration(seconds: 1));
    expect(player.sleepAt.value, isNotNull);
    await until(() => !player.playing);
    expect(player.sleepAt.value, isNull);
    await player.stop();
  });

  testWidgets('un archivo borrado no detiene la lista', (_) async {
    final (library, player) = await open();
    await library.pickFolder();
    final rock = library.folders.firstWhere((p) => p.name == 'Rock');
    await File('${dir.path}/${rock.songs.first.path}').delete();
    await player.playList(rock, shuffle: false);
    await until(
      () =>
          player.current.value == rock.songs.last.path &&
          player.position > Duration.zero,
    );
    await player.stop();
  });

  testWidgets('la letra sigue a la canción, salta y se ajusta', (tester) async {
    final (library, player) = await open();
    await library.pickFolder();
    final rock = library.folders.firstWhere((p) => p.name == 'Rock');
    final song = rock.songs.last;
    await library.lyrics.save(
      song.path,
      const Lyrics(
        original: '[00:00]primera\n[00:10]segunda\n[00:20]tercera',
        translation: 'first\nsecond\nthird',
      ),
    );
    addTearDown(() => library.lyrics.save(song.path, const Lyrics()));
    await player.playList(rock, start: song);
    await until(() => player.playing);
    await tester.pumpWidget(MusicApp(library: library, player: player));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(song.title).last);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Letra'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    Color? colorOf(String line) =>
        tester.widget<Text>(find.text(line)).style?.color;
    expect(colorOf('primera'), accent);
    expect(find.text('second'), findsOneWidget);

    await tester.tap(find.text('segunda'));
    await until(() => player.position >= const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 500));
    expect(player.position.inSeconds, inInclusiveRange(10, 13));
    expect(colorOf('segunda'), accent);

    // Al ajustar, tocar una línea no salta: dice que es la que suena.
    await tester.tap(find.byTooltip('Opciones de la letra'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Ajustar tiempos'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('tercera'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(player.position.inSeconds, lessThan(18));
    expect(
      library.lyrics[song.path].offset.inSeconds,
      inInclusiveRange(-9, -3),
    );
    expect(colorOf('tercera'), accent);
    await player.stop();
  });
}
