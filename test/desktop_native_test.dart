@TestOn('linux || windows')
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:x314_music/desktop/desktop_native.dart';

void main() {
  final native = DesktopNative();
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('x314'));
  tearDown(() => dir.delete(recursive: true));

  Future<File> write(String path) async {
    final file = File(p.joinAll([dir.path, ...path.split('/')]));
    await file.parent.create(recursive: true);
    return file.writeAsString('x');
  }

  Matcher fails(String code) =>
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', code));

  test(
    'lista audios con rutas relativas y URI que vuelven al archivo',
    () async {
      const songs = ['Rock/Años 80/50% #1 ñ.MP3', 'suelta.opus'];
      for (final path in [
        ...songs, 'Rock/portada.jpg', '.oculta/a.mp3', 'Rock/.a.mp3', //
      ]) {
        await write(path);
      }
      final found = await native.listAudio(dir.path);
      expect(found.map((f) => f.path), unorderedEquals(songs));
      for (final f in found) {
        expect(await File(Uri.parse(f.uri).toFilePath()).exists(), isTrue);
      }
    },
  );

  test('un enlace circular no se recorre sin fin', () async {
    await write('Rock/a.mp3');
    await Link(p.join(dir.path, 'Rock', 'vuelta')).create(dir.path);
    expect(await native.listAudio(dir.path), hasLength(1));
  }, testOn: 'linux');

  test('una carpeta borrada da un error legible', () async {
    final gone = p.join(dir.path, 'nada');
    expect(await native.hasAccess(gone), isFalse);
    await expectLater(native.listAudio(gone), fails('list_failed'));
    await expectLater(native.readText(gone), fails('io_failed'));
  });

  test('la copia se guarda y se lee', () async {
    final path = p.join(dir.path, 'copia.json');
    await native.writeText(path, '{"ñ": "日本"}');
    expect(await native.readText(path), '{"ñ": "日本"}');
  });

  final ffmpeg = Process.runSync(Platform.isWindows ? 'where' : 'which', [
    'ffmpeg',
  ]).exitCode;

  group('importar', () {
    Future<String> video(String name, List<String> options) async {
      final path = p.join(dir.path, name);
      final result = await Process.run('ffmpeg', [
        '-v', 'error', '-f', 'lavfi', '-i', 'color=s=64x64:d=1', //
        '-f', 'lavfi', '-i', 'sine=d=1', '-shortest', ...options, path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return path;
    }

    test('extrae el audio, no repite y no deja restos', () async {
      final source = await video('Banda - Uno.mp4', ['-c:a', 'aac']);
      final tree = await Directory(p.join(dir.path, 'musica')).create();
      Future<void> import() => native.importVideo(
        (uri: source, name: 'Banda: Uno.mp4'),
        tree: tree.path,
        folder: 'Rock/Nueva',
      );
      await import();
      final found = await native.listAudio(tree.path);
      expect(found.single.path, 'Rock/Nueva/Banda_ Uno.m4a');
      await expectLater(import(), fails('exists'));
      expect(
        await Directory(p.join(tree.path, 'Rock', 'Nueva')).list().length,
        1,
      );
    });

    test('explica por qué no se puede', () async {
      final mute = await video('mudo.mp4', ['-an']);
      final ac3 = await video('ac3.mkv', ['-c:a', 'ac3']);
      final broken = (await write('roto.mp4')).path;
      Future<void> import(String path) => native.importVideo(
        (uri: path, name: p.basename(path)),
        tree: dir.path,
        folder: 'Rock',
      );
      await expectLater(import(mute), fails('no_audio'));
      await expectLater(import(ac3), fails('unsupported'));
      await expectLater(import(broken), fails('import_failed'));
    });
  }, skip: ffmpeg == 0 ? false : 'Falta ffmpeg');
}
