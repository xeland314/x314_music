import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../native.dart';

/// Lo mismo que [Native] hace en Android, con el sistema de archivos de Linux
/// o Windows. Las "URI" de carpetas y copias son aquí rutas normales; las de
/// las canciones, `file://`.
class DesktopNative extends Native {
  static const _audio = {
    '.mp3', '.m4a', '.aac', '.ogg', '.oga', '.opus', '.flac', '.wav', '.wma', //
    '.aif', '.aiff',
  };
  static const _video = ['mp4', 'm4v', 'mov', 'webm', 'mkv'];

  /// Igual que en Android: la carpeta debe poder copiarse entre sistemas.
  static final _forbidden = RegExp(r'[\\/:*?"<>|\x00-\x1f]');

  /// Copias más grandes que esto no son de la app.
  static const _maxTextBytes = 16 * 1024 * 1024;

  @override
  Future<String?> pickFolder() =>
      getDirectoryPath(confirmButtonText: 'Usar esta carpeta');

  @override
  Future<bool> hasAccess(String uri) => Directory(uri).exists();

  @override
  Future<bool> canWrite(String uri) => Directory(uri).exists();

  @override
  Future<List<({String path, String uri})>> listAudio(String uri) async {
    final found = <({String path, String uri})>[];
    final visited = <String>{};

    Future<void> visit(Directory dir, String prefix) async {
      // Un enlace a una carpeta superior daría vueltas sin fin.
      if (!visited.add(await dir.resolveSymbolicLinks())) return;
      await for (final entry in dir.list()) {
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        if (entry is Directory) {
          try {
            await visit(entry, '$prefix$name/');
          } on FileSystemException {
            // Una subcarpeta sin permiso no impide leer las demás.
          }
        } else if (entry is File &&
            _audio.contains(p.extension(name).toLowerCase())) {
          found.add((
            path: '$prefix$name',
            uri: Uri.file(entry.absolute.path).toString(),
          ));
        }
      }
    }

    await _io(
      'list_failed',
      'No se pudo leer',
      () => visit(Directory(uri), ''),
    );
    return found;
  }

  @override
  Future<List<Video>> pickVideos() async {
    // Antes de hacer elegir videos que luego no se podrían importar.
    await _tool('ffmpeg');
    await _tool('ffprobe');
    final files = await openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Videos', extensions: _video),
      ],
      confirmButtonText: 'Importar',
    );
    return [for (final f in files) (uri: f.path, name: p.basename(f.path))];
  }

  @override
  Future<void> importVideo(
    Video video, {
    required String tree,
    required String folder,
  }) async {
    final codec = await _codecOf(video.uri);
    final (extension, options) = switch (codec) {
      '' => throw PlatformException(
        code: 'no_audio',
        message: 'El video no tiene audio',
      ),
      'aac' => ('m4a', const ['-movflags', '+faststart']),
      'opus' => ('opus', const <String>[]),
      'vorbis' => ('ogg', const <String>[]),
      'mp3' => ('mp3', const <String>[]),
      _ => throw PlatformException(
        code: 'unsupported',
        message: 'Formato de audio no compatible ($codec)',
      ),
    };

    await _io('import_failed', 'No se pudo importar', () async {
      final parts = [
        for (final part in folder.split('/'))
          if (part.replaceAll(_forbidden, '_').trim() case final name
              when name.isNotEmpty)
            name,
      ];
      final parent = Directory(p.joinAll([tree, ...parts]));
      await parent.create(recursive: true);

      final base = p
          .basenameWithoutExtension(video.name)
          .replaceAll(_forbidden, '_')
          .trim();
      final name = '${base.isEmpty ? 'audio' : base}.$extension';
      await for (final entry in parent.list()) {
        // Windows no distingue mayúsculas.
        if (p.basename(entry.path).toLowerCase() == name.toLowerCase()) {
          throw PlatformException(
            code: 'exists',
            message: 'Ya está en la playlist',
          );
        }
      }

      // Oculto hasta estar completo: un escaneo no debe ver medio archivo.
      final temp = File(p.join(parent.path, '.importando.$extension'));
      try {
        final result = await Process.run(await _tool('ffmpeg'), [
          '-nostdin', '-v', 'error', '-y', //
          '-i', video.uri, '-map', '0:a:0', '-vn', '-c:a', 'copy', //
          ...options, temp.path,
        ], stderrEncoding: const Utf8Codec(allowMalformed: true));
        if (result.exitCode != 0) {
          throw PlatformException(
            code: 'import_failed',
            message: 'No se pudo extraer el audio',
          );
        }
        await temp.rename(p.join(parent.path, name));
      } finally {
        if (await temp.exists()) await temp.delete();
      }
    });
  }

  Future<String> _codecOf(String video) async {
    final result = await Process.run(await _tool('ffprobe'), [
      '-v', 'error', '-select_streams', 'a:0', //
      '-show_entries', 'stream=codec_name', '-of', 'csv=p=0', video,
    ], stderrEncoding: const Utf8Codec(allowMalformed: true));
    if (result.exitCode != 0) {
      throw PlatformException(
        code: 'import_failed',
        message: 'No se pudo leer el video',
      );
    }
    return (result.stdout as String).trim();
  }

  /// El programa [name] junto a la app o en el PATH.
  Future<String> _tool(String name) async {
    final file = Platform.isWindows ? '$name.exe' : name;
    final folders = [
      p.dirname(Platform.resolvedExecutable),
      ...(Platform.environment['PATH'] ?? '').split(
        Platform.isWindows ? ';' : ':',
      ),
    ];
    for (final folder in folders) {
      if (folder.isEmpty) continue;
      final path = p.join(folder, file);
      if (await File(path).exists()) return path;
    }
    throw PlatformException(
      code: 'no_ffmpeg',
      message: Platform.isWindows
          ? 'Para importar videos instala FFmpeg (winget install ffmpeg) y '
                'vuelve a abrir la app.'
          : 'Para importar videos instala FFmpeg (sudo apt install ffmpeg).',
    );
  }

  @override
  Future<String?> createFile(String name) async => (await getSaveLocation(
    suggestedName: name,
    confirmButtonText: 'Guardar',
  ))?.path;

  @override
  Future<String?> pickFile() async => (await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Copia de seguridad', extensions: ['json']),
    ],
  ))?.path;

  @override
  Future<void> writeText(String uri, String text) => _io(
    'io_failed',
    'No se pudo guardar el archivo',
    () => File(uri).writeAsString(text, flush: true),
  );

  @override
  Future<String> readText(String uri) =>
      _io('io_failed', 'No se pudo leer el archivo', () async {
        final file = File(uri);
        if (await file.length() > _maxTextBytes) {
          throw const FileSystemException('archivo demasiado grande');
        }
        return utf8.decode(await file.readAsBytes(), allowMalformed: true);
      });

  // En escritorio no hay widget de inicio: los controles del sistema los
  // atiende audio_service.
  @override
  Future<void> updateWidget({
    String? title,
    String? subtitle,
    required bool playing,
  }) async {}

  @override
  Future<void> listenWidget(
    Future<void> Function(String action) onAction,
  ) async {}

  /// La interfaz solo entiende de [PlatformException], como en Android.
  Future<T> _io<T>(
    String code,
    String failure,
    Future<T> Function() task,
  ) async {
    try {
      return await task();
    } on FileSystemException catch (e) {
      final detail = e.osError?.message ?? e.message;
      throw PlatformException(code: code, message: '$failure: $detail');
    }
  }
}
