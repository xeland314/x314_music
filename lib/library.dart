import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup.dart';
import 'lyrics.dart';
import 'native.dart';
import 'song.dart';

enum PlaylistKind { all, favorites, folder }

@immutable
class Playlist {
  const Playlist(this.kind, this.name, this.songs);

  final PlaylistKind kind;
  final String name;
  final List<Song> songs;

  String get id => '${kind.name}:$name';
}

/// Resultado de una importación: cuántas entraron y por qué fallaron las demás.
typedef ImportResult = ({
  int added,
  List<({String name, String reason})> skipped,
});

/// Canciones de la carpeta elegida, favoritos y nombres editados.
class Library extends ChangeNotifier {
  Library(this._prefs, this._native, {LyricsStore? lyrics})
    : lyrics = lyrics ?? LyricsStore() {
    _edits = {
      for (final e in _readMap('edits').entries)
        e.key: SongNames.fromJson(e.value as Map<String, dynamic>),
    };
    _favorites = (_prefs.getStringList('favorites') ?? const []).toSet();
    _setFiles(_readMap('files').cast<String, String>());
  }

  final SharedPreferences _prefs;
  final Native _native;
  final LyricsStore lyrics;

  late final Map<String, SongNames> _edits;
  late final Set<String> _favorites;

  Map<String, String> _files = const {}; // ruta relativa → URI
  Map<String, Song> _songs = const {};

  bool scanning = false;
  String? error;

  /// Avance de la importación en curso, o null si no hay ninguna.
  ({int done, int total})? importing;

  String? get folderUri => _prefs.getString('folder');
  bool get isEmpty => _songs.isEmpty;
  Song? operator [](String path) => _songs[path];
  bool isFavorite(String path) => _favorites.contains(path);

  Playlist get all =>
      Playlist(PlaylistKind.all, 'Todas', _songs.values.toList());

  Playlist get favorites => Playlist(PlaylistKind.favorites, 'Favoritos', [
    for (final s in _songs.values)
      if (isFavorite(s.path)) s,
  ]);

  List<Playlist> get folders {
    final groups = <String, List<Song>>{};
    for (final song in _songs.values) {
      (groups[song.folder] ??= []).add(song);
    }
    final names = groups.keys.toList()..sort(_compare);
    return [
      for (final n in names)
        Playlist(
          PlaylistKind.folder,
          n.isEmpty ? 'Sin carpeta' : n,
          groups[n]!,
        ),
    ];
  }

  /// La playlist de la carpeta de [song].
  Playlist folderOf(Song song) =>
      folders.firstWhere((p) => p.songs.first.folder == song.folder);

  /// Canciones que contienen todas las palabras de [query].
  List<Song> search(String query) {
    final words = foldText(query).split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const [];
    return [
      for (final s in _songs.values)
        if (foldText('${s.title} ${s.artist} ${s.path}') case final text
            when words.every(text.contains))
          s,
    ];
  }

  /// La misma playlist con su contenido actual; null si ya no existe.
  Playlist? refresh(Playlist p) => switch (p.kind) {
    PlaylistKind.all => all,
    PlaylistKind.favorites => favorites,
    PlaylistKind.folder => folders.where((f) => f.name == p.name).firstOrNull,
  };

  Future<void> pickFolder() async {
    final String? uri;
    try {
      uri = await _native.pickFolder();
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
      notifyListeners();
      return;
    }
    if (uri == null) return;
    await _prefs.setString('folder', uri);
    await scan();
  }

  Future<void> scan() async {
    final folder = folderUri;
    if (folder == null || scanning) return;
    scanning = true;
    error = null;
    notifyListeners();
    try {
      if (!await _native.hasAccess(folder)) {
        error = 'Ya no hay permiso para leer la carpeta. Elígela otra vez.';
      } else {
        final found = await _native.listAudio(folder);
        _setFiles({for (final f in found) f.path: f.uri});
        await _prefs.setString('files', jsonEncode(_files));
        if (_files.isEmpty) error = 'No hay archivos de audio en esa carpeta.';
      }
    } on PlatformException catch (e) {
      error = 'No se pudo leer la carpeta: ${e.message ?? e.code}';
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  Future<bool> canImport() async {
    final folder = folderUri;
    return folder != null && await _native.canWrite(folder);
  }

  Future<List<Video>> pickVideos() => _native.pickVideos();

  /// Extrae el audio de [videos] a la subcarpeta [folder]. Un video que falla
  /// no detiene a los demás.
  Future<ImportResult> importVideos(List<Video> videos, String folder) async {
    final tree = folderUri!;
    var added = 0;
    final skipped = <({String name, String reason})>[];
    try {
      for (final (i, video) in videos.indexed) {
        importing = (done: i, total: videos.length);
        notifyListeners();
        try {
          await _native.importVideo(video, tree: tree, folder: folder);
          added++;
        } on PlatformException catch (e) {
          skipped.add((name: video.name, reason: e.message ?? e.code));
        }
      }
    } finally {
      importing = null;
      notifyListeners();
    }
    if (added > 0) await scan();
    return (added: added, skipped: skipped);
  }

  Future<void> toggleFavorite(String path) async {
    if (!_favorites.remove(path)) _favorites.add(path);
    notifyListeners();
    await _saveFavorites();
  }

  /// Guarda el nombre editado, o recupera el del archivo si [names] es null.
  Future<void> rename(String path, SongNames? names) async {
    if (names == null) {
      _edits.remove(path);
    } else {
      _edits[path] = names;
    }
    _setFiles(_files);
    notifyListeners();
    await _saveEdits();
  }

  Future<Backup> backup() async {
    await lyrics.loaded;
    return Backup(
      favorites: {..._favorites},
      edits: {..._edits},
      lyrics: lyrics.all,
    );
  }

  /// Guarda [backup] donde elija el usuario; false si cancela.
  Future<bool> exportBackup(Backup backup) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final uri = await _native.createFile('x314_music-copia-$today.json');
    if (uri == null) return false;
    await _native.writeText(uri, backup.encode());
    return true;
  }

  /// La copia que elija el usuario; null si cancela. Lanza [FormatException]
  /// si el archivo no es una copia.
  Future<Backup?> pickBackup() async {
    final uri = await _native.pickFile();
    return uri == null ? null : Backup.decode(await _native.readText(uri));
  }

  /// Suma [backup] a lo que ya hay; si algo choca, gana la copia.
  Future<void> restore(Backup backup) async {
    await lyrics.saveAll(backup.lyrics);
    _favorites.addAll(backup.favorites);
    _edits.addAll(backup.edits);
    _setFiles(_files);
    notifyListeners();
    await _saveFavorites();
    await _saveEdits();
  }

  Future<void> _saveFavorites() =>
      _prefs.setStringList('favorites', _favorites.toList());

  Future<void> _saveEdits() => _prefs.setString('edits', jsonEncode(_edits));

  Map<String, dynamic> _readMap(String key) {
    final raw = _prefs.getString(key);
    return raw == null ? {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  void _setFiles(Map<String, String> files) {
    _files = files;
    final songs = [
      for (final e in files.entries)
        Song.fromFile(path: e.key, uri: e.value, edited: _edits[e.key]),
    ];
    songs.sort((a, b) {
      final byArtist = _compare(a.artist, b.artist);
      return byArtist != 0 ? byArtist : _compare(a.title, b.title);
    });
    _songs = {for (final s in songs) s.path: s};
  }

  static int _compare(String a, String b) {
    // Lo que no tiene artista (o carpeta) va al final.
    if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
}
