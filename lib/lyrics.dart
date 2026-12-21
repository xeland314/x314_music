import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Letra asignada a una canción, tal como se pegó o se descargó.
@immutable
class Lyrics {
  const Lyrics({
    this.original = '',
    this.translation = '',
    this.offset = Duration.zero,
  });

  Lyrics.fromJson(Map<String, dynamic> json)
    : original = json['original'] as String,
      translation = json['translation'] as String,
      offset = Duration(milliseconds: json['offset'] as int);

  final String original;
  final String translation;

  /// Cuánto más tarde suena en este archivo que en la letra (por ejemplo, por
  /// la introducción de un videoclip).
  final Duration offset;

  bool get isEmpty => original.trim().isEmpty && translation.trim().isEmpty;

  Lyrics copyWith({String? original, String? translation, Duration? offset}) =>
      Lyrics(
        original: original ?? this.original,
        translation: translation ?? this.translation,
        offset: offset ?? this.offset,
      );

  Map<String, dynamic> toJson() => {
    'original': original,
    'translation': translation,
    'offset': offset.inMilliseconds,
  };
}

/// [time] es null si la letra no está sincronizada. Un [text] vacío es una
/// pausa entre estrofas.
typedef LyricLine = ({Duration? time, String text});

final _timeTag = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _wordTime = RegExp(r'<\d+:\d{1,2}(?:[.:]\d{1,3})?>');
// "[Coro]", "[Verse 1: NAYEON]", "[ar:TWICE]": rótulos, no se cantan.
final _label = RegExp(r'^\[[^\]]*\]$');

/// Lee texto simple o LRC ("[01:23.45] línea").
List<LyricLine> parseLyrics(String source) {
  final timed = <LyricLine>[];
  final plain = <LyricLine>[];
  for (final raw in const LineSplitter().convert(source)) {
    final times = <Duration>[];
    var text = raw.trim();
    for (
      var tag = _timeTag.matchAsPrefix(text);
      tag != null;
      tag = _timeTag.matchAsPrefix(text)
    ) {
      times.add(
        Duration(
          minutes: int.parse(tag[1]!),
          seconds: int.parse(tag[2]!),
          milliseconds: int.parse((tag[3] ?? '').padRight(3, '0')),
        ),
      );
      text = text.substring(tag.end).trim();
    }
    text = text.replaceAll(_wordTime, '').trim();
    if (_label.hasMatch(text)) continue;
    timed.addAll([for (final t in times) (time: t, text: text)]);
    if (text.isNotEmpty || (plain.isNotEmpty && plain.last.text.isNotEmpty)) {
      plain.add((time: null, text: text));
    }
  }
  if (timed.isEmpty) {
    if (plain.isNotEmpty && plain.last.text.isEmpty) plain.removeLast();
    return plain;
  }
  return timed..sort((a, b) => a.time!.compareTo(b.time!));
}

int countSung(List<LyricLine> lines) =>
    lines.where((l) => l.text.isNotEmpty).length;

/// Línea que suena en [position], o -1 si aún no empieza o no hay tiempos.
int activeLine(List<LyricLine> lines, Duration position) =>
    lines.lastIndexWhere((l) => l.time != null && l.time! <= position);

/// La traducción de cada línea de [original], o null si no tienen el mismo
/// número de líneas y no se sabe cuál va con cuál.
List<String>? pairTranslation(
  List<LyricLine> original,
  List<LyricLine> translation,
) {
  if (translation.isEmpty || countSung(original) != countSung(translation)) {
    return null;
  }
  final sung = translation.where((l) => l.text.isNotEmpty).iterator;
  return [
    for (final line in original)
      if (line.text.isNotEmpty && sung.moveNext()) sung.current.text else '',
  ];
}

/// Letras guardadas en el dispositivo, por ruta de canción. Van en un archivo
/// aparte: en SharedPreferences se reescribirían con cada guardado de sesión.
class LyricsStore extends ChangeNotifier {
  LyricsStore([this._file]);

  File? _file;
  Map<String, Lyrics> _all = {};

  late final Future<void> loaded = _load();

  Lyrics operator [](String path) => _all[path] ?? const Lyrics();

  Map<String, Lyrics> get all => Map.unmodifiable(_all);

  Future<void> save(String path, Lyrics lyrics) => saveAll({path: lyrics});

  /// Guarda [changes] y conserva las demás; una letra vacía quita la que haya.
  Future<void> saveAll(Map<String, Lyrics> changes) async {
    await loaded;
    final next = {..._all, ...changes}..removeWhere((_, l) => l.isEmpty);
    // Se escribe aparte y se renombra: un corte no deja el archivo a medias.
    final file = _file!;
    File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode(next), flush: true)
      ..renameSync(file.path);
    _all = next;
    notifyListeners();
  }

  Future<void> _load() async {
    final file = _file ??= File(
      '${(await getApplicationSupportDirectory()).path}/lyrics.json',
    );
    if (!file.existsSync()) return;
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    _all = {
      for (final e in json.entries)
        e.key: Lyrics.fromJson(e.value as Map<String, dynamic>),
    };
  }
}
