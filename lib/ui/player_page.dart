import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../library.dart';
import '../player.dart';
import 'edit_dialog.dart';
import 'lyrics_page.dart';
import 'mini_player.dart';
import 'playlist_page.dart';
import 'queue_sheet.dart';
import 'theme.dart';

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([library, player.current, player.source]),
    builder: (context, _) {
      final path = player.current.value;
      final song = path == null ? null : library[path];
      final source = player.source.value;
      return Scaffold(
        appBar: AppBar(
          title: Text(source),
          centerTitle: true,
          actions: [
            if (song != null)
              IconButton(
                tooltip: 'Letra',
                icon: const Icon(Icons.lyrics_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        LyricsPage(library: library, player: player),
                  ),
                ),
              ),
            _SleepButton(player: player),
            if (song != null)
              IconButton(
                tooltip: 'Editar título y artista',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showEditDialog(context, library, song),
              ),
          ],
        ),
        body: song == null
            ? const Center(
                child: Text('Esta canción ya no está en la carpeta.'),
              )
            : SafeArea(
                child: Narrow(
                  maxWidth: 560,
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight,
                          minWidth: box.maxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 16,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              Cover(
                                name: source,
                                size: max(
                                  120,
                                  min(box.maxWidth - 56, box.maxHeight * .45),
                                ),
                              ),
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          song.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineSmall,
                                        ),
                                        if (song.artist.isNotEmpty)
                                          Text(
                                            song.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: context.mutedColor,
                                              fontSize: 16,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  FavoriteButton(
                                    favorite: library.isFavorite(song.path),
                                    onPressed: () =>
                                        library.toggleFavorite(song.path),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              _SeekBar(player: player),
                              const SizedBox(height: 8),
                              _Controls(player: player),
                              const SizedBox(height: 8),
                              QueueButton(library: library, player: player),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.player});

  final MusicPlayer player;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration?>(
    stream: widget.player.durationStream,
    initialData: widget.player.duration,
    builder: (context, total) => StreamBuilder<Duration>(
      stream: widget.player.positionStream,
      initialData: widget.player.position,
      builder: (context, position) {
        final length = total.data ?? Duration.zero;
        final end = length.inMilliseconds.toDouble();
        final now = (_dragging ?? position.data!.inMilliseconds.toDouble())
            .clamp(0.0, end);
        return Column(
          children: [
            Slider(
              padding: const EdgeInsets.symmetric(vertical: 12),
              max: end > 0 ? end : 1,
              value: now,
              semanticFormatterCallback: (v) =>
                  formatDuration(Duration(milliseconds: v.round())),
              onChanged: end > 0 ? (v) => setState(() => _dragging = v) : null,
              onChangeEnd: (v) async {
                await widget.player.seek(Duration(milliseconds: v.round()));
                if (mounted) setState(() => _dragging = null);
              },
            ),
            DefaultTextStyle.merge(
              style: TextStyle(
                color: context.mutedColor,
                fontSize: 13,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(formatDuration(Duration(milliseconds: now.round()))),
                  Text(formatDuration(length)),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _Controls extends StatelessWidget {
  const _Controls({required this.player});

  final MusicPlayer player;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      StreamBuilder<bool>(
        stream: player.shuffleStream,
        initialData: player.shuffling,
        builder: (context, snapshot) {
          final on = snapshot.data!;
          return IconButton(
            tooltip: on ? 'Desactivar aleatorio' : 'Activar aleatorio',
            color: on ? context.accentColor : context.mutedColor,
            onPressed: () => player.setShuffleMode(
              on ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
            ),
            icon: const Icon(Icons.shuffle),
          );
        },
      ),
      IconButton(
        tooltip: 'Anterior',
        iconSize: 40,
        onPressed: player.skipToPrevious,
        icon: const Icon(Icons.skip_previous),
      ),
      PlayButton(player: player, large: true),
      IconButton(
        tooltip: 'Siguiente',
        iconSize: 40,
        onPressed: player.skipToNext,
        icon: const Icon(Icons.skip_next),
      ),
      StreamBuilder<LoopMode>(
        stream: player.loopStream,
        initialData: player.loop,
        builder: (context, snapshot) {
          final (tooltip, icon, next) = switch (snapshot.data!) {
            LoopMode.off => (
              'Sin repetir',
              Icons.repeat,
              AudioServiceRepeatMode.all,
            ),
            LoopMode.all => (
              'Repitiendo la lista',
              Icons.repeat,
              AudioServiceRepeatMode.one,
            ),
            LoopMode.one => (
              'Repitiendo la canción',
              Icons.repeat_one,
              AudioServiceRepeatMode.none,
            ),
          };
          return IconButton(
            tooltip: tooltip,
            color: snapshot.data == LoopMode.off
                ? context.mutedColor
                : context.accentColor,
            onPressed: () => player.setRepeatMode(next),
            icon: Icon(icon),
          );
        },
      ),
    ],
  );
}

class _SleepButton extends StatelessWidget {
  const _SleepButton({required this.player});

  final MusicPlayer player;

  static const _minutes = [10, 15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: player.sleepAt,
    builder: (context, at, _) => IconButton(
      tooltip: at == null
          ? 'Temporizador de apagado'
          : 'Se apaga a las ${TimeOfDay.fromDateTime(at).format(context)}',
      color: at == null ? null : context.accentColor,
      icon: Icon(at == null ? Icons.bedtime_outlined : Icons.bedtime),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text('Apagar la música en…'),
                  subtitle: at == null
                      ? null
                      : Text(
                          'Programado a las '
                          '${TimeOfDay.fromDateTime(at).format(context)}',
                        ),
                ),
                for (final m in _minutes)
                  ListTile(
                    title: Text('$m minutos'),
                    onTap: () {
                      player.setSleep(Duration(minutes: m));
                      Navigator.of(sheet).pop();
                    },
                  ),
                if (at != null)
                  ListTile(
                    leading: const Icon(Icons.close),
                    title: const Text('Quitar temporizador'),
                    onTap: () {
                      player.setSleep(null);
                      Navigator.of(sheet).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
