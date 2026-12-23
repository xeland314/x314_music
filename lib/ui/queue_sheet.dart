import 'dart:math';

import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import 'theme.dart';

/// Botón con el puesto de la canción en la cola; abre la lista completa.
class QueueButton extends StatelessWidget {
  const QueueButton({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<String>>(
    stream: player.queueStream,
    initialData: player.queuePaths,
    builder: (context, snapshot) {
      final paths = snapshot.data!;
      final at = paths.indexOf(player.current.value ?? '') + 1;
      return TextButton.icon(
        icon: const Icon(Icons.queue_music),
        label: Text(at == 0 ? 'Lista' : 'Lista · $at de ${paths.length}'),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => _QueueSheet(library: library, player: player),
        ),
      );
    },
  );
}

/// Lo que está sonando, en el orden en que suena.
class _QueueSheet extends StatefulWidget {
  const _QueueSheet({required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayer(:current, :source) = widget.player;
    // Alto fijo por fila, para poder abrir la lista ya en la canción en curso.
    final rowHeight = 28 + MediaQuery.textScalerOf(context).scale(44);
    final maxHeight = MediaQuery.sizeOf(context).height * .7;
    return StreamBuilder<List<String>>(
      stream: widget.player.queueStream,
      initialData: widget.player.queuePaths,
      builder: (context, snapshot) => ListenableBuilder(
        listenable: Listenable.merge([widget.library, current, source]),
        builder: (context, _) {
          final paths = snapshot.data!;
          final height = min(rowHeight * paths.length, maxHeight);
          _scroll ??= ScrollController(
            // Deja a la vista la canción anterior.
            initialScrollOffset:
                ((paths.indexOf(current.value ?? '') - 1) * rowHeight).clamp(
                  0,
                  rowHeight * paths.length - height,
                ),
          );
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    source.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(countSongs(paths.length)),
                ),
                Flexible(
                  child: SizedBox(
                    height: height,
                    child: ListView.builder(
                      controller: _scroll,
                      itemExtent: rowHeight,
                      itemCount: paths.length,
                      itemBuilder: (_, i) => _tile(paths[i]),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tile(String path) {
    final song = widget.library[path];
    final playing = path == widget.player.current.value;
    return ListTile(
      key: ValueKey(path),
      selected: playing,
      enabled: song != null,
      leading: Icon(playing ? Icons.volume_up : Icons.music_note),
      title: Text(
        song?.title ?? path.split('/').last,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: song == null || song.artist.isEmpty
          ? null
          : Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => widget.player.playQueued(path),
    );
  }
}
