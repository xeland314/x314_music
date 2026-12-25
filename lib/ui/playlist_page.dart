import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import '../song.dart';
import 'edit_dialog.dart';
import 'mini_player.dart';
import 'theme.dart';

class PlaylistPage extends StatelessWidget {
  const PlaylistPage({
    super.key,
    required this.playlist,
    required this.library,
    required this.player,
  });

  final Playlist playlist;
  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([library, player.current]),
    builder: (context, _) {
      final list =
          library.refresh(playlist) ??
          Playlist(playlist.kind, playlist.name, const [], path: playlist.path);
      return Scaffold(
        appBar: AppBar(title: Text(list.name)),
        body: list.songs.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    list.kind == PlaylistKind.favorites
                        ? 'Toca el corazón de una canción para guardarla aquí.'
                        : 'Esta carpeta ya no tiene canciones.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.mutedColor),
                  ),
                ),
              )
            : Narrow(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _Header(list: list, player: player),
                    ),
                    if (list.albums.isNotEmpty)
                      PlaylistGrid(
                        playlists: list.albums,
                        library: library,
                        player: player,
                      ),
                    if (list.albums.isNotEmpty && list.loose.isNotEmpty)
                      SliverToBoxAdapter(
                        child: ListTile(
                          title: Text(
                            'Canciones sueltas',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ),
                    SliverList.builder(
                      itemCount: list.loose.length,
                      itemBuilder: (_, i) => SongTile(
                        song: list.loose[i],
                        list: list,
                        library: library,
                        player: player,
                      ),
                    ),
                  ],
                ),
              ),
        bottomNavigationBar: MiniPlayer(library: library, player: player),
      );
    },
  );
}

/// "17 canciones · 3 álbumes".
String describe(Playlist list) {
  final songs = countSongs(list.songs.length);
  final count = list.albums.length;
  if (count == 0) return songs;
  // Si dentro hay más niveles, son artistas u otra cosa, no álbumes.
  final nested = list.albums.any((a) => a.albums.isNotEmpty);
  final (one, many) = nested ? ('carpeta', 'carpetas') : ('álbum', 'álbumes');
  return '$songs · $count ${count == 1 ? one : many}';
}

/// Portadas que abren su playlist; va dentro de un CustomScrollView.
class PlaylistGrid extends StatelessWidget {
  const PlaylistGrid({
    super.key,
    required this.playlists,
    required this.library,
    required this.player,
  });

  final List<Playlist> playlists;
  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
    sliver: SliverGrid.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        mainAxisSpacing: 20,
        crossAxisSpacing: 16,
        childAspectRatio: .74,
      ),
      itemCount: playlists.length,
      itemBuilder: (context, i) => _PlaylistTile(
        playlist: playlists[i],
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistPage(
              playlist: playlists[i],
              library: library,
              player: player,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({required this.playlist, required this.onTap});

  final Playlist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (_, box) => Cover(name: playlist.name, size: box.maxWidth),
        ),
        const SizedBox(height: 8),
        Text(
          playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          describe(playlist),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.mutedColor, fontSize: 13),
        ),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.list, required this.player});

  final Playlist list;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
    child: Row(
      children: [
        Cover(name: list.name, size: 104),
        const SizedBox(width: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(describe(list), style: TextStyle(color: context.mutedColor)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => player.playList(list, shuffle: false),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Reproducir'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => player.playList(list, shuffle: true),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Aleatorio'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.list,
    required this.library,
    required this.player,
    this.showFolder = false,
  });

  final Song song;

  /// Lo que suena al tocarla, empezando por ella.
  final Playlist list;
  final Library library;
  final MusicPlayer player;
  final bool showFolder;

  @override
  Widget build(BuildContext context) {
    final favorite = library.isFavorite(song.path);
    final subtitle = showFolder
        ? [
            song.artist,
            song.folder.replaceAll('/', ' · '),
          ].where((t) => t.isNotEmpty).join(' · ')
        : song.artist.isNotEmpty
        ? song.artist
        : list.kind == PlaylistKind.folder
        ? null
        : song.folder.replaceAll('/', ' · ');
    return ListTile(
      selected: player.current.value == song.path,
      title: Text(song.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null || subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => player.playList(list, start: song),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FavoriteButton(
            favorite: favorite,
            onPressed: () => library.toggleFavorite(song.path),
          ),
          IconButton(
            tooltip: 'Editar título y artista',
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => showEditDialog(context, library, song),
          ),
        ],
      ),
    );
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({
    super.key,
    required this.favorite,
    required this.onPressed,
  });

  final bool favorite;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: favorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
    onPressed: onPressed,
    icon: Icon(
      favorite ? Icons.favorite : Icons.favorite_border,
      color: favorite ? favoriteColor(Theme.of(context).brightness) : null,
    ),
  );
}
