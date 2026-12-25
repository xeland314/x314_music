import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:x314_music/backup.dart';
import 'package:x314_music/library.dart';
import 'package:x314_music/lyrics.dart';
import 'package:x314_music/native.dart';
import 'package:x314_music/song.dart';
import 'package:x314_music/ui/backup_flow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const always = 'Rock/Bon Jovi   Always.m4a';
  const cancion = 'Other/Zoé   Canción.m4a';
  late Directory dir;
  late String? file; // contenido del archivo elegido; null = cancelar

  setUp(() {
    dir = Directory.systemTemp.createTempSync('copia');
    file = '';
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('x314/native'), (
          call,
        ) async {
          switch (call.method) {
            case 'pickFolder':
              return 'content://tree';
            case 'hasAccess':
              return true;
            case 'listAudio':
              return [
                {'path': always, 'uri': 'content://1'},
                {'path': cancion, 'uri': 'content://2'},
              ];
            case 'createFile' || 'pickFile':
              return file == null ? null : 'content://copia';
            case 'writeText':
              file = (call.arguments as Map)['text'] as String;
            case 'readText':
              return file;
          }
          return null;
        });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Library> phone(String name) async {
    SharedPreferences.setMockInitialValues({});
    final library = Library(
      await SharedPreferences.getInstance(),
      Native(),
      lyrics: LyricsStore(File('${dir.path}/$name.json')),
    );
    await library.pickFolder();
    return library;
  }

  test('una copia pasa todo a otro teléfono sin borrar lo suyo', () async {
    final a = await phone('a');
    await a.toggleFavorite(always);
    await a.rename(always, const SongNames(title: 'Siempre', artist: 'BJ'));
    await a.lyrics.save(
      always,
      const Lyrics(
        original: '[00:01]빛',
        translation: 'luz',
        offset: Duration(milliseconds: -500),
      ),
    );
    expect(await a.exportBackup(await a.backup()), isTrue);

    final b = await phone('b');
    await b.toggleFavorite(cancion);
    await b.lyrics.save(cancion, const Lyrics(original: 'propia'));
    await b.lyrics.save(always, const Lyrics(original: 'vieja'));
    await b.restore((await b.pickBackup())!);

    expect(b.favorites.songs.map((s) => s.path).toSet(), {always, cancion});
    expect(b[always]!.title, 'Siempre');
    expect(b.lyrics[always].original, '[00:01]빛');
    expect(b.lyrics[always].translation, 'luz');
    expect(b.lyrics[always].offset, const Duration(milliseconds: -500));
    expect(b.lyrics[cancion].original, 'propia');

    // Y queda guardado.
    final reopened = Library(await SharedPreferences.getInstance(), Native());
    expect(reopened.favorites.songs, hasLength(2));
    expect(reopened[always]!.artist, 'BJ');
  });

  test('cancelar no hace nada', () async {
    final library = await phone('a');
    file = null;
    expect(await library.exportBackup(await library.backup()), isFalse);
    expect(await library.pickBackup(), isNull);
  });

  test('rechaza archivos que no son copias', () {
    for (final bad in [
      '',
      'hola',
      '[]',
      '{}',
      '{"app":"x314_music"}',
      '{"app":"x314_music","version":1,"favorites":[1],"edits":{},"lyrics":{}}',
    ]) {
      expect(
        () => Backup.decode(bad),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'mensaje',
            contains('no es una copia'),
          ),
        ),
        reason: bad,
      );
    }
    expect(
      () => Backup.decode(jsonEncode({'app': 'x314_music', 'version': 99})),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'mensaje',
          contains('más nueva'),
        ),
      ),
    );
  });

  test('buscar ignora tildes, mayúsculas y orden', () async {
    final library = await phone('a');
    List<String> find(String q) => [for (final s in library.search(q)) s.path];
    expect(find('CANCION zoe'), [cancion]);
    expect(find('canción'), [cancion]);
    expect(find('canción'), [cancion]);
    expect(find('rock jovi'), [always]);
    expect(find('always zoe'), isEmpty);
    expect(find('  '), isEmpty);
    expect(library.folderOf(library[cancion]!).name, 'Other');
  });

  testWidgets('restaurar pide confirmación y avisa de lo que falta', (
    tester,
  ) async {
    final library = (await tester.runAsync(() => phone('a')))!;
    file = const Backup(
      favorites: {always, 'Otra/x.m4a'},
      edits: {},
      lyrics: {},
    ).encode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => restoreBackup(context, library),
              child: const Text('restaurar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('restaurar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 de sus 2 canciones'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(library.favorites.songs, isEmpty);

    await tester.tap(find.text('restaurar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurar'));
    // Las letras se cargaron en tiempo real: hay que dejarlo avanzar.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(library.favorites.songs, hasLength(1));
    expect(find.textContaining('Copia restaurada'), findsOneWidget);
  });

  test('una copia anterior encuentra las canciones movidas', () async {
    final a = await phone('a');
    file = const Backup(
      favorites: {'Seal/Bon Jovi   Always.m4a', 'Seal/otra.m4a'},
      edits: {
        'Seal/Bon Jovi   Always.m4a': SongNames(title: 'Siempre', artist: ''),
      },
      lyrics: {},
    ).encode();
    final backup = (await a.pickBackup())!;
    expect(backup.favorites, {always, 'Seal/otra.m4a'});
    await a.restore(backup);
    expect(a.favorites.songs.single.title, 'Siempre');
  });
}
