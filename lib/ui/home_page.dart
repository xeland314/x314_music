import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import 'backup_flow.dart';
import 'import_flow.dart';
import 'mini_player.dart';
import 'playlist_page.dart';
import 'search_page.dart';
import 'theme.dart';
import 'theme_setting.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.library,
    required this.player,
    required this.theme,
  });

  final Library library;
  final MusicPlayer player;
  final ThemeSetting theme;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Tu música'),
        actions: [
          if (!library.isEmpty)
            IconButton(
              tooltip: 'Buscar canción',
              icon: const Icon(Icons.search),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SearchPage(library: library, player: player),
                ),
              ),
            ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Opciones',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (library.folderUri != null) ...[
                PopupMenuItem(
                  value: () => importVideos(context, library),
                  enabled: library.importing == null,
                  child: const Text('Importar videos'),
                ),
                PopupMenuItem(
                  value: library.scan,
                  child: const Text('Buscar canciones nuevas'),
                ),
                PopupMenuItem(
                  value: library.pickFolder,
                  child: const Text('Cambiar carpeta'),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: () => saveBackup(context, library),
                  child: const Text('Guardar copia de seguridad'),
                ),
                PopupMenuItem(
                  value: () => restoreBackup(context, library),
                  child: const Text('Restaurar copia'),
                ),
                const PopupMenuDivider(),
              ],
              PopupMenuItem(
                value: () => chooseTheme(context, theme),
                child: const Text('Tema'),
              ),
            ],
          ),
        ],
        bottom: _progress(library),
      ),
      body: library.isEmpty
          ? _Welcome(library: library)
          : _Playlists(library: library, player: player),
      bottomNavigationBar: MiniPlayer(library: library, player: player),
    ),
  );
}

PreferredSizeWidget? _progress(Library library) {
  final importing = library.importing;
  if (importing != null) {
    return PreferredSize(
      preferredSize: const Size.fromHeight(40),
      child: Column(
        children: [
          Text('Importando ${importing.done + 1} de ${importing.total}…'),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: importing.done / importing.total),
        ],
      ),
    );
  }
  if (!library.scanning) return null;
  return const PreferredSize(
    preferredSize: Size.fromHeight(4),
    child: LinearProgressIndicator(),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.library});

  final Library library;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const Cover(name: 'Todas', size: 160),
          const SizedBox(height: 32),
          Text(
            library.error ??
                'Elige la carpeta donde copiaste tu música. '
                    'Cada subcarpeta será una playlist.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: library.scanning ? null : library.pickFolder,
            child: const Text('Elegir carpeta'),
          ),
        ],
      ),
    ),
  );
}

class _Playlists extends StatelessWidget {
  const _Playlists({required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) {
    final error = library.error;
    final playlists = [library.all, library.favorites, ...library.folders];
    return CustomScrollView(
      slivers: [
        if (error != null)
          SliverToBoxAdapter(
            child: ListTile(
              leading: Icon(Icons.error_outline, color: context.accentColor),
              title: Text(error),
            ),
          ),
        SliverPadding(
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
        ),
      ],
    );
  }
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
          countSongs(playlist.songs.length),
          maxLines: 1,
          style: TextStyle(color: context.mutedColor, fontSize: 13),
        ),
      ],
    ),
  );
}
