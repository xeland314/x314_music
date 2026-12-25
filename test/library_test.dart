import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:x314_music/library.dart';
import 'package:x314_music/lyrics.dart';
import 'package:x314_music/native.dart';
import 'package:x314_music/song.dart';
import 'package:x314_music/ui/playlist_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('x314/native');
  var access = true;
  late List<String> paths;
  late Directory dir;

  setUp(() {
    access = true;
    dir = Directory.systemTemp.createTempSync('biblioteca');
    paths = [
      'Rock/Bon Jovi   Always.m4a',
      'Anime/videoplayback.m4a',
      'suelta.m4a',
    ];
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => switch (call.method) {
            'pickFolder' => 'content://tree',
            'hasAccess' => access,
            'listAudio' => [
              for (final p in paths) {'path': p, 'uri': 'content://$p'},
            ],
            _ => null,
          },
        );
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<Library> open() async => Library(
    await SharedPreferences.getInstance(),
    Native(),
    lyrics: LyricsStore(File('${dir.path}/letras.json')),
  );

  test('cada subcarpeta es una playlist', () async {
    final library = await open();
    await library.pickFolder();
    expect(library.all.songs, hasLength(3));
    expect(library.folders.map((p) => p.name), [
      'Anime',
      'Rock',
      'Sin carpeta',
    ]);
  });

  test('canciones, favoritos y ediciones sobreviven al reinicio', () async {
    final library = await open();
    await library.pickFolder();
    await library.toggleFavorite('Anime/videoplayback.m4a');
    await library.rename(
      'Anime/videoplayback.m4a',
      const SongNames(title: 'Hikaru Nara', artist: 'Goose house'),
    );

    final reopened = await open();
    expect(reopened.favorites.songs.single.title, 'Hikaru Nara');
    await reopened.scan();
    expect(reopened.favorites.songs.single.artist, 'Goose house');

    await reopened.rename('Anime/videoplayback.m4a', null);
    expect(reopened.favorites.songs.single.title, 'videoplayback');
  });

  test('sin permiso avisa y conserva lo conocido', () async {
    final library = await open();
    await library.pickFolder();
    access = false;
    await library.scan();
    expect(library.error, isNotNull);
    expect(library.all.songs, hasLength(3));
  });

  test('importar: un video que falla no detiene a los demás', () async {
    final library = await open();
    await library.pickFolder();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final saved = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'importVideo':
          final args = call.arguments as Map;
          if (args['name'] == 'mudo.mp4') {
            throw PlatformException(code: 'no_audio', message: 'Sin audio');
          }
          saved.add('${args['folder']}/${args['name']}');
          return null;
        case 'hasAccess':
          return true;
        case 'listAudio':
          return [
            for (final s in saved) {'path': s, 'uri': 'content://$s'},
          ];
      }
      return null;
    });

    final progress = <int>[];
    library.addListener(() {
      if (library.importing case final i?) progress.add(i.done);
    });
    final result = await library.importVideos([
      (uri: 'content://a', name: 'a.webm'),
      (uri: 'content://b', name: 'mudo.mp4'),
      (uri: 'content://c', name: 'c.mp4'),
    ], 'Nueva');

    expect(result.added, 2);
    expect(result.skipped, [(name: 'mudo.mp4', reason: 'Sin audio')]);
    expect(progress, [0, 1, 2]);
    expect(library.importing, isNull);
    expect(library.folders.single.name, 'Nueva');
    expect(library.folders.single.songs, hasLength(2));
  });

  test('las subcarpetas son álbumes de su carpeta', () async {
    paths = [
      'Twice/The Feels.m4a',
      'Twice/Strategy/Kiss.m4a',
      'Twice/Between 1&2/Basics.m4a',
      'Twice/Between 1&2/Trouble.m4a',
      'Kpop/Itzy/Checkmate/Sneakers.m4a',
      'suelta.m4a',
    ];
    final library = await open();
    await library.pickFolder();
    final [kpop, twice, root] = library.folders;
    expect(root.name, 'Sin carpeta');
    expect(twice.albums.map((a) => a.name), ['Between 1&2', 'Strategy']);
    expect(twice.loose.single.title, 'The Feels');
    // Suenan en el orden en que se ven.
    expect(twice.songs.map((s) => s.title), [
      'Basics',
      'Trouble',
      'Kiss',
      'The Feels',
    ]);
    expect(describe(twice), '4 canciones · 2 álbumes');
    expect(describe(kpop), '1 canción · 1 carpeta');

    final album = library.folderOf(library['Twice/Strategy/Kiss.m4a']!);
    expect((album.name, album.path), ('Strategy', 'Twice/Strategy'));
    expect(library.refresh(album)?.songs, hasLength(1));
    final deep = library.folderOf(library['Kpop/Itzy/Checkmate/Sneakers.m4a']!);
    expect(deep.name, 'Checkmate');
    expect(library.folderOf(library['suelta.m4a']!).name, 'Sin carpeta');
  });

  test('mover una canción conserva favorito, nombre y letra', () async {
    const old = 'Anime/videoplayback.m4a';
    const now = 'Goose house/Álbum/videoplayback.m4a';
    final library = await open();
    await library.pickFolder();
    await library.toggleFavorite(old);
    await library.rename(old, const SongNames(title: 'Hikaru', artist: 'G'));
    await library.lyrics.save(old, const Lyrics(original: 'la'));

    // Mientras falta el archivo, no se pierde nada.
    paths = ['suelta.m4a'];
    await library.scan();
    paths = [now, 'suelta.m4a'];
    await library.scan();
    expect(library.favorites.songs.single.path, now);
    expect(library[now]!.title, 'Hikaru');
    expect(library.lyrics[now].original, 'la');

    final reopened = await open();
    await reopened.lyrics.loaded;
    expect(reopened.favorites.songs.single.title, 'Hikaru');
    expect(reopened.lyrics.all.keys, [now]);
  });

  test('con nombres repetidos no adivina', () async {
    paths = ['A/x.m4a', 'B/x.m4a'];
    final library = await open();
    await library.pickFolder();
    await library.toggleFavorite('A/x.m4a');

    // Se borra una: la otra no hereda nada.
    paths = ['B/x.m4a'];
    await library.scan();
    expect(library.favorites.songs, isEmpty);

    // Se mueven las dos: no se sabe cuál es cuál.
    paths = ['A/x.m4a', 'B/x.m4a'];
    await library.scan();
    paths = ['C/x.m4a', 'D/x.m4a'];
    await library.scan();
    expect(library.favorites.songs, isEmpty);

    // Vuelve a su sitio: sigue siendo favorita.
    paths = ['A/x.m4a', 'B/x.m4a'];
    await library.scan();
    expect(library.favorites.songs.single.path, 'A/x.m4a');
  });
}
