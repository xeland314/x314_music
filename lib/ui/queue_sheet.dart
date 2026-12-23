import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import 'theme.dart';

/// Botón con la canción que sigue y el puesto de la actual; abre la lista.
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
      final next = library[player.nextPath ?? '']?.title;
      return TextButton.icon(
        icon: const Icon(Icons.queue_music),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                next == null ? 'Lista' : 'Sigue: $next',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (at > 0) Text(' · $at de ${paths.length}'),
          ],
        ),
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

/// Lo que está sonando, en el orden en que suena. Se puede reordenar y quitar
/// canciones sin cambiar la playlist.
class _QueueSheet extends StatefulWidget {
  const _QueueSheet({required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> {
  ScrollController? _scroll;
  late List<String> _paths = widget.player.queuePaths;
  late final StreamSubscription<List<String>> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.player.queueStream.listen(
      (paths) => setState(() => _paths = paths),
    );
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MusicPlayer(:current, :source) = widget.player;
    // Alto fijo por fila, para poder abrir la lista ya en la canción en curso.
    final rowHeight = 28 + MediaQuery.textScalerOf(context).scale(44);
    final maxHeight = MediaQuery.sizeOf(context).height * .7;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.library, current, source]),
      builder: (context, _) {
        final height = min(rowHeight * _paths.length, maxHeight);
        _scroll ??= ScrollController(
          // Deja a la vista la canción anterior.
          initialScrollOffset:
              ((_paths.indexOf(current.value ?? '') - 1) * rowHeight).clamp(
                0,
                rowHeight * _paths.length - height,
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
                subtitle: Text(countSongs(_paths.length)),
              ),
              Flexible(
                child: SizedBox(
                  height: height,
                  child: ReorderableListView.builder(
                    scrollController: _scroll,
                    buildDefaultDragHandles: false,
                    itemExtent: rowHeight,
                    itemCount: _paths.length,
                    onReorderItem: _move,
                    itemBuilder: (_, i) => _tile(i),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // La lista cambia ya, sin esperar al reproductor, para que no parpadee.
  void _move(int from, int to) {
    final path = _paths[from];
    setState(
      () => _paths = [..._paths]
        ..removeAt(from)
        ..insert(to, path),
    );
    unawaited(widget.player.moveQueued(path, to));
  }

  void _remove(String path) {
    setState(() => _paths = [..._paths]..remove(path));
    unawaited(widget.player.removeQueued(path));
  }

  Widget _tile(int index) {
    final path = _paths[index];
    final song = widget.library[path];
    final current = widget.player.current;
    final playing = path == current.value;
    return Dismissible(
      key: ValueKey(path),
      direction: playing ? DismissDirection.none : DismissDirection.horizontal,
      confirmDismiss: (_) async => path != current.value,
      onDismissed: (_) => _remove(path),
      background: const _RemoveBackground(Alignment.centerLeft),
      secondaryBackground: const _RemoveBackground(Alignment.centerRight),
      child: ListTile(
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
        trailing: ReorderableDragStartListener(
          index: index,
          child: const MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.drag_handle, semanticLabel: 'Mover'),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveBackground extends StatelessWidget {
  const _RemoveBackground(this.alignment);

  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.errorContainer,
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: const Icon(
      Icons.playlist_remove,
      semanticLabel: 'Quitar de la lista',
    ),
  );
}
