import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import 'player_page.dart';
import 'theme.dart';

/// Barra inferior con la canción en curso; abre el reproductor completo.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([library, player.current, player.source]),
    builder: (context, _) {
      final path = player.current.value;
      final song = path == null ? null : library[path];
      if (song == null) return const SizedBox.shrink();
      return Material(
        color: context.surfaceColor,
        child: SafeArea(
          top: false,
          child: ListTile(
            leading: Cover(name: player.source.value, size: 44),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: song.artist.isEmpty
                ? null
                : Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlayButton(player: player),
                IconButton(
                  tooltip: 'Siguiente',
                  onPressed: player.skipToNext,
                  icon: const Icon(Icons.skip_next),
                ),
              ],
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => PlayerPage(library: library, player: player),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.player, this.large = false});

  final MusicPlayer player;
  final bool large;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: player.playingStream,
    initialData: player.playing,
    builder: (context, snapshot) {
      final playing = snapshot.data!;
      final icon = Icon(playing ? Icons.pause : Icons.play_arrow);
      final tooltip = playing ? 'Pausar' : 'Reproducir';
      return large
          ? IconButton.filled(
              tooltip: tooltip,
              iconSize: 44,
              padding: const EdgeInsets.all(16),
              onPressed: player.toggle,
              icon: icon,
            )
          : IconButton(tooltip: tooltip, onPressed: player.toggle, icon: icon);
    },
  );
}
