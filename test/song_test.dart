import 'package:flutter_test/flutter_test.dart';
import 'package:x314_music/song.dart';

void main() {
  // Nombres reales de la colección → (artista, título).
  const cases = {
    'Bon Jovi   Always.m4a': ('Bon Jovi', 'Always'),
    'Set It Off   Duality[1].m4a': ('Set It Off', 'Duality'),
    'Set It Off    Partners in Crime  Lyrics.m4a': (
      'Set It Off',
      'Partners in Crime',
    ),
    'Castle of Glass (Official Video)   Linkin Park.m4a': (
      'Linkin Park',
      'Castle of Glass',
    ),
    'Gorillaz   Feel Good Inc (Official Video).m4a': (
      'Gorillaz',
      'Feel Good Inc',
    ),
    'The Rolling Stones   Paint It, Black (Official Lyric Video)[1].m4a': (
      'The Rolling Stones',
      'Paint It, Black',
    ),
    'Moby u0026 The Void Pacific Choir   In This Cold Place (Official Video).m4a':
        ('Moby & The Void Pacific Choir', 'In This Cold Place'),
    'Official髭男dism - Cry Baby［Official Video］.m4a': (
      'Official髭男dism',
      'Cry Baby',
    ),
    "BLACKPINK - 'STAY' M-V.m4a": ('BLACKPINK', "'STAY'"),
    '[MV] IU(아이유)_LILAC(라일락).m4a': ('IU(아이유)', 'LILAC(라일락)'),
    'TWICE 「Doughnut」 Music Video.m4a': ('', 'TWICE 「Doughnut」'),
    'ROSÉ - Gone MV.m4a': ('ROSÉ', 'Gone'),
    'videoplayback (5).m4a': ('', 'videoplayback (5)'),
    'Rag.m4a': ('', 'Rag'),
    '[Official Video].m4a': ('', '[Official Video]'),
  };

  cases.forEach((file, expected) {
    test(file, () {
      final names = SongNames.fromFileName(file);
      expect((names.artist, names.title), expected);
    });
  });

  test('la carpeta sale de la ruta y la edición manda sobre el archivo', () {
    final song = Song.fromFile(
      path: 'Rock/videoplayback (1).m4a',
      uri: 'content://x',
      edited: const SongNames(title: 'T', artist: 'A'),
    );
    expect((song.folder, song.title, song.artist), ('Rock', 'T', 'A'));
    expect(Song.fromFile(path: 'a.m4a', uri: 'content://a').folder, '');
  });
}
