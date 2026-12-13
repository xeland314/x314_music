import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:x314_music/lrclib.dart';
import 'package:x314_music/lyrics.dart';
import 'package:x314_music/song.dart';
import 'package:x314_music/ui/lyrics_editor.dart';
import 'package:x314_music/ui/lyrics_search.dart';

const song = Song(path: 'Rock/a.m4a', uri: '', title: 'Uno', artist: 'Banda');

Map<String, Object?> record(
  String title,
  num duration, {
  String? plain = 'la la',
  String? synced,
}) => {
  'trackName': title,
  'artistName': '밴드',
  'albumName': null,
  'duration': duration,
  'plainLyrics': plain,
  'syncedLyrics': synced,
};

LrcLib api(Object? body, {int status = 200, Map<String, String>? headers}) =>
    LrcLib(
      MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          headers: headers ?? const {},
        ),
      ),
    );

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    LrcLib.resetBlock();
    dir = Directory.systemTemp.createTempSync('letras');
    file = File('${dir.path}/lyrics.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('parseLyrics', () {
    test('LRC: tiempos, repeticiones, etiquetas y pausas', () {
      final lines = parseLyrics(
        '[ar:Banda]\r\n[00:12.5]Uno\n[00:10.25][01:00.123] <00:10.25>Coro\n'
        '[00:20]',
      );
      expect(lines, [
        (time: const Duration(seconds: 10, milliseconds: 250), text: 'Coro'),
        (time: const Duration(seconds: 12, milliseconds: 500), text: 'Uno'),
        (time: const Duration(seconds: 20), text: ''),
        (time: const Duration(seconds: 60, milliseconds: 123), text: 'Coro'),
      ]);
    });

    test('texto simple: sin rótulos y con estrofas separadas', () {
      final lines = parseLyrics('\n[Verse 1: A]\nuno\n\n\n[Coro]\ndos\n\n');
      expect(lines.map((l) => l.text), ['uno', '', 'dos']);
      expect(parseLyrics('  \n'), isEmpty);
    });

    test('línea activa', () {
      final lines = parseLyrics('[00:01]a\n[00:03]b');
      expect(activeLine(lines, Duration.zero), -1);
      expect(activeLine(lines, const Duration(seconds: 2)), 0);
      expect(activeLine(lines, const Duration(seconds: 9)), 1);
      expect(activeLine(parseLyrics('a\nb'), Duration.zero), -1);
    });
  });

  test('la traducción solo se empareja si tiene las mismas líneas', () {
    final original = parseLyrics('[00:01]a\n[00:02]\n[00:03]b');
    expect(pairTranslation(original, parseLyrics('x\ny')), ['x', '', 'y']);
    expect(pairTranslation(original, parseLyrics('x')), isNull);
    expect(pairTranslation(original, const []), isNull);
  });

  test('las letras sobreviven al reinicio y se pueden quitar', () async {
    await LyricsStore(file).save(
      song.path,
      const Lyrics(
        original: '빛',
        translation: 'luz',
        offset: Duration(seconds: -2),
      ),
    );
    final store = LyricsStore(file);
    await store.loaded;
    expect(store[song.path].original, '빛');
    expect(store[song.path].translation, 'luz');
    expect(store[song.path].offset, const Duration(seconds: -2));

    await store.save(song.path, const Lyrics());
    final empty = LyricsStore(file);
    await empty.loaded;
    expect(empty[song.path].isEmpty, isTrue);
  });

  group('LrcLib', () {
    test(
      'se identifica, descarta instrumentales y ordena por duración',
      () async {
        late http.Request sent;
        final client = LrcLib(
          MockClient((request) async {
            sent = request;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode([
                  record('Álbum', 353),
                  record('Instrumental', 366, plain: null),
                  record('Videoclip', 365.8, synced: '[00:01]빛'),
                ]),
              ),
              200,
            );
          }),
        );
        final found = await client.search(
          'Uno & Banda',
          length: const Duration(seconds: 367),
        );
        expect(found.map((r) => r.title), ['Videoclip', 'Álbum']);
        expect(found.first.lyrics, '[00:01]빛');
        expect(found.first.artist, '밴드');
        expect(found.last.synced, isFalse);
        expect(sent.url.queryParameters, {'q': 'Uno & Banda'});
        expect(sent.headers['User-Agent'], contains('/'));
      },
    );

    test('respeta Retry-After sin volver a llamar al servidor', () async {
      var calls = 0;
      final client = LrcLib(
        MockClient((_) async {
          calls++;
          return http.Response(
            'no soy JSON',
            429,
            headers: {'retry-after': '40'},
          );
        }),
      );
      final busy = throwsA(
        isA<LrcLibException>().having((e) => e.message, 'm', contains('40 s')),
      );
      await expectLater(client.search('a'), busy);
      await expectLater(client.search('a'), busy);
      expect(calls, 1);
    });

    test('los fallos llegan como mensajes legibles', () async {
      final error = throwsA(isA<LrcLibException>());
      await expectLater(api('x', status: 500).search('a'), error);
      await expectLater(api({'no': 'lista'}).search('a'), error);
      final offline = LrcLib(
        MockClient((_) => throw const SocketException('sin red')),
      );
      await expectLater(offline.search('a'), error);
    });
  });

  // Las pantallas se abren desde otra para comprobar que se cierran.
  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('elegir un resultado conserva la traducción', (tester) async {
    final store = LyricsStore(file);
    await store.save(
      song.path,
      const Lyrics(translation: 'luz', offset: Duration(seconds: 3)),
    );
    await open(
      tester,
      LyricsSearchPage(
        song: song,
        store: store,
        length: const Duration(seconds: 100),
        api: api([
          record('Otra', 50),
          record('Buena', 100, synced: '[00:01]빛'),
        ]),
      ),
    );
    expect(find.text('Uno Banda'), findsOneWidget);
    expect(find.text('Coincide'), findsOneWidget);
    await tester.tap(find.text('Buena'));
    await tester.pumpAndSettle();
    expect(find.text('빛'), findsOneWidget);
    await tester.tap(find.text('Usar esta letra'));
    await tester.pumpAndSettle();

    expect(find.text('abrir'), findsOneWidget);
    expect(store[song.path].original, '[00:01]빛');
    expect(store[song.path].translation, 'luz');
    expect(store[song.path].offset, Duration.zero);
  });

  testWidgets('sin resultados y con error se explica qué pasó', (tester) async {
    await open(
      tester,
      LyricsSearchPage(song: song, store: LyricsStore(file), api: api([])),
    );
    expect(find.textContaining('No hay letras'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      LyricsSearchPage(
        song: song,
        store: LyricsStore(file),
        api: api('x', status: 500),
      ),
    );
    expect(find.textContaining('500'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });

  testWidgets('el editor avisa antes de perder cambios y guarda', (
    tester,
  ) async {
    final store = LyricsStore(file);
    await store.loaded;
    await open(tester, LyricsEditorPage(song: song, store: store));
    await tester.enterText(find.byType(TextField), 'uno\ndos');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Traducción (0)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'one\ntwo');
    await tester.pumpAndSettle();
    expect(find.textContaining('cada línea con su traducción'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(store[song.path].original, 'uno\ndos');
    expect(store[song.path].translation, 'one\ntwo');
  });
}
