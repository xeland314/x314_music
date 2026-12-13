import 'package:flutter/foundation.dart';

/// Una canción de la carpeta elegida. [path] (relativa a esa carpeta) es su
/// identidad: favoritos y ediciones sobreviven a un nuevo escaneo.
@immutable
class Song {
  const Song({
    required this.path,
    required this.uri,
    required this.title,
    required this.artist,
  });

  factory Song.fromFile({
    required String path,
    required String uri,
    SongNames? edited,
  }) {
    final names = edited ?? SongNames.fromFileName(path.split('/').last);
    return Song(path: path, uri: uri, title: names.title, artist: names.artist);
  }

  final String path;
  final String uri;
  final String title;
  final String artist;

  /// Subcarpeta que la contiene; vacía si está en la raíz.
  String get folder {
    final cut = path.lastIndexOf('/');
    return cut < 0 ? '' : path.substring(0, cut);
  }

  String get fileName => path.split('/').last;
}

/// Título y artista, deducidos del nombre de archivo o editados a mano.
@immutable
class SongNames {
  const SongNames({required this.title, required this.artist});

  SongNames.fromJson(Map<String, dynamic> json)
    : title = json['title'] as String,
      artist = json['artist'] as String;

  static final _extension = RegExp(r'\.[A-Za-z0-9]{2,4}$');
  static final _copyMark = RegExp(r'\[\d+\]\s*$');
  static final _noiseGroup = RegExp(
    r'[(\[（［【『][^)\]）］】』]*'
    r'(?:official|lyrics?|\bvideo\b|\baudio\b|\bletra\b|\bm/?v\b|\bamv\b|sub\.? español)'
    r'[^)\]）］】』]*[)\]）］】』]',
    caseSensitive: false,
    unicode: true,
  );
  static final _noiseTail = RegExp(
    r'\s+(?:official\s+)?(?:(?:music|lyric)\s+video|m[-/]?v|lyrics)\s*$',
    caseSensitive: false,
  );
  // Seal (yt-dlp) termina los nombres con el ID del video: "[hbcGx4MGUMg]".
  static final _videoId = RegExp(r'\s*\[[\w-]{11}\]$');
  static final _channelTail = RegExp(
    r'\s*(?:\||//|\s-\s+sub español|\slyrics\b|\s@\w+$).*$',
    caseSensitive: false,
  );
  // "TWICE 「Doughnut」", "NAYEON “BOY”".
  static final _quotedTitle = RegExp(
    r'''^(.+?)\s*(?:'(.+)'|"(.+)"|“(.+)”|「(.+)」)$''',
  );
  static final _separator = RegExp(r'\s+[-–—_]\s+|_|\s{2,}');
  static final _edges = RegExp(r'^[\s\-–—_]+|[\s\-–—_]+$');

  /// "Bon Jovi   Always (Official Video)[1].m4a" → Bon Jovi / Always.
  factory SongNames.fromFileName(String fileName) {
    final base = fileName.replaceFirst(_extension, '');
    var text = base.replaceAll('u0026', '&').replaceFirst(_copyMark, '');
    if (_videoId.hasMatch(text)) {
      text = text
          .replaceFirst(_videoId, '')
          .replaceAll('⧸', '/')
          .replaceAll('＂', '"')
          .replaceAll('｜', '|')
          .replaceFirst(_channelTail, '');
    }

    // "Castle of Glass (Official Video)   Linkin Park": aquí el título va
    // primero, porque la etiqueta acompaña al título y no al artista.
    final noise = _noiseGroup.firstMatch(text);
    final titleFirst =
        noise != null &&
        noise.start > 0 &&
        !_separator.hasMatch(text.substring(0, noise.start).trim()) &&
        RegExp(r'^\s{2,}\S').hasMatch(text.substring(noise.end));

    text = text
        .replaceAll(_noiseGroup, titleFirst ? '   ' : ' ')
        .replaceFirst(_noiseTail, '')
        .replaceAll(_edges, '');
    // Quitar una etiqueta puede dejar dos espacios que no separan nada.
    if (noise != null && !titleFirst) {
      text = text.replaceAll(RegExp(r'(?<=\S) {2}(?=\S)'), ' ');
    }
    if (text.isEmpty) return SongNames(title: base, artist: '');

    final split = _separator.firstMatch(text);
    if (split == null || split.start == 0) {
      final quoted = _quotedTitle.firstMatch(text);
      if (quoted != null) {
        final title = [2, 3, 4, 5].map(quoted.group).nonNulls.first;
        return SongNames(title: title, artist: quoted.group(1)!);
      }
      return SongNames(title: text, artist: '');
    }
    final left = text.substring(0, split.start).replaceAll(_edges, '');
    final right = text
        .substring(split.end)
        .replaceAll(_edges, '')
        .replaceAll(RegExp(r'\s{2,}'), ' ');
    if (left.isEmpty || right.isEmpty) {
      return SongNames(title: text, artist: '');
    }
    return titleFirst
        ? SongNames(title: left, artist: right)
        : SongNames(title: right, artist: left);
  }

  final String title;
  final String artist;

  Map<String, dynamic> toJson() => {'title': title, 'artist': artist};
}

const _accents = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
  'ñ': 'n', 'ç': 'c',
};
final _accented = RegExp('[${_accents.keys.join()}]');
final _combining = RegExp('[\u0300-\u036f]');

/// Texto para comparar sin distinguir mayúsculas ni tildes.
String foldText(String text) => text
    .toLowerCase()
    .replaceAll(_combining, '')
    .replaceAllMapped(_accented, (m) => _accents[m[0]]!);
