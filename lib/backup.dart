import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'lyrics.dart';
import 'song.dart';

/// Lo que el usuario hizo a mano y no está en los archivos de música. Todo va
/// por ruta relativa, así que vale para otro dispositivo con las mismas carpetas.
@immutable
class Backup {
  const Backup({
    required this.favorites,
    required this.edits,
    required this.lyrics,
  });

  /// Lanza [FormatException] si [source] no es una copia de esta app.
  factory Backup.decode(String source) {
    try {
      final json = jsonDecode(source) as Map<String, dynamic>;
      if (json['app'] != _app) throw const FormatException();
      if ((json['version'] as int) > _version) {
        throw const FormatException(
          'La copia es de una versión más nueva de la app. Actualízala primero.',
        );
      }
      return Backup(
        favorites: (json['favorites'] as List).cast<String>().toSet(),
        edits: {
          for (final e in (json['edits'] as Map<String, dynamic>).entries)
            e.key: SongNames.fromJson(e.value as Map<String, dynamic>),
        },
        lyrics: {
          for (final e in (json['lyrics'] as Map<String, dynamic>).entries)
            e.key: Lyrics.fromJson(e.value as Map<String, dynamic>),
        },
      );
    } on FormatException catch (e) {
      if (e.message.startsWith('La copia')) rethrow;
      throw const FormatException(_invalid);
    } on TypeError {
      throw const FormatException(_invalid);
    }
  }

  static const _app = 'x314_music';
  static const _version = 1;
  static const _invalid = 'Ese archivo no es una copia de seguridad de la app.';

  final Set<String> favorites;
  final Map<String, SongNames> edits;
  final Map<String, Lyrics> lyrics;

  bool get isEmpty => favorites.isEmpty && edits.isEmpty && lyrics.isEmpty;

  /// Canciones de las que guarda algo.
  Set<String> get paths => {...favorites, ...edits.keys, ...lyrics.keys};

  /// La misma copia con las rutas de [moved] (anterior → actual) cambiadas.
  Backup relocate(Map<String, String> moved) => Backup(
    favorites: {for (final p in favorites) moved[p] ?? p},
    edits: {for (final e in edits.entries) moved[e.key] ?? e.key: e.value},
    lyrics: {for (final e in lyrics.entries) moved[e.key] ?? e.key: e.value},
  );

  String encode() => const JsonEncoder.withIndent(' ').convert({
    'app': _app,
    'version': _version,
    'favorites': favorites.toList(),
    'edits': edits,
    'lyrics': lyrics,
  });
}
