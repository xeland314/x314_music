import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:x314_music/library.dart';
import 'package:x314_music/native.dart';
import 'package:x314_music/song.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('x314/native');
  var access = true;

  setUp(() {
    access = true;
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => switch (call.method) {
            'pickFolder' => 'content://tree',
            'hasAccess' => access,
            'listAudio' => [
              {'path': 'Rock/Bon Jovi   Always.m4a', 'uri': 'content://1'},
              {'path': 'Anime/videoplayback.m4a', 'uri': 'content://2'},
              {'path': 'suelta.m4a', 'uri': 'content://3'},
            ],
            _ => null,
          },
        );
  });

  Future<Library> open() async =>
      Library(await SharedPreferences.getInstance(), Native());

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
}
