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
}
