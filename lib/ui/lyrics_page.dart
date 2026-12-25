import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../library.dart';
import '../lyrics.dart';
import '../player.dart';
import '../song.dart';
import 'lyrics_editor.dart';
import 'lyrics_search.dart';
import 'mini_player.dart';
import 'theme.dart';

/// Letra de la canción en curso; cambia sola al pasar a la siguiente.
class LyricsPage extends StatefulWidget {
  const LyricsPage({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  /// Canción cuyos tiempos se están ajustando.
  String? _adjusting;

  LyricsStore get _store => widget.library.lyrics;

  void _search(Song song) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LyricsSearchPage(
        song: song,
        store: _store,
        length: widget.player.duration,
      ),
    ),
  );

  void _edit(Song song) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LyricsEditorPage(song: song, store: _store),
    ),
  );

  void _remove(Song song) {
    final old = _store[song.path];
    _store.save(song.path, const Lyrics());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Letra quitada'),
        persist: false,
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => _store.save(song.path, old),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _store.loaded,
    builder: (context, loading) => ListenableBuilder(
      listenable: Listenable.merge([
        widget.library,
        widget.player.current,
        _store,
      ]),
      builder: (context, _) {
        final path = widget.player.current.value;
        final song = path == null ? null : widget.library[path];
        final ready =
            loading.connectionState == ConnectionState.done &&
            !loading.hasError;
        final lyrics = song == null ? const Lyrics() : _store[song.path];
        final lines = parseLyrics(lyrics.original);
        final synced = lines.any((l) => l.time != null);
        final adjusting = synced && _adjusting == path;
        return Scaffold(
          appBar: AppBar(
            title: song == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(song.title, overflow: TextOverflow.ellipsis),
                      if (song.artist.isNotEmpty)
                        Text(
                          song.artist,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.mutedColor,
                            fontSize: 14,
                          ),
                        ),
                    ],
                  ),
            actions: [
              PlayButton(player: widget.player),
              if (song != null && ready && !lyrics.isEmpty)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Opciones de la letra',
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => _edit(song),
                      child: const Text('Editar letra y traducción'),
                    ),
                    if (synced)
                      PopupMenuItem(
                        value: () => setState(() => _adjusting = path),
                        child: const Text('Ajustar tiempos'),
                      ),
                    PopupMenuItem(
                      value: () => _search(song),
                      child: const Text('Buscar otra en LRCLIB'),
                    ),
                    PopupMenuItem(
                      value: () => _remove(song),
                      child: const Text('Quitar letra'),
                    ),
                  ],
                ),
            ],
          ),
          body: switch (song) {
            _ when loading.hasError => const Center(
              child: Text('No se pudieron leer las letras guardadas.'),
            ),
            _ when !ready => const Center(child: CircularProgressIndicator()),
            null => const Center(
              child: Text('Esta canción ya no está en la carpeta.'),
            ),
            final song when lyrics.isEmpty => _Empty(
              onSearch: () => _search(song),
              onPaste: () => _edit(song),
            ),
            final song => _LyricsView(
              key: ValueKey((song.path, lyrics.original, lyrics.translation)),
              lines: lines,
              translation: parseLyrics(lyrics.translation),
              offset: lyrics.offset,
              player: widget.player,
              adjusting: adjusting,
              onOffset: (offset) =>
                  _store.save(song.path, lyrics.copyWith(offset: offset)),
            ),
          },
          bottomNavigationBar: adjusting
              ? _AdjustBar(
                  offset: lyrics.offset,
                  onOffset: (offset) =>
                      _store.save(song!.path, lyrics.copyWith(offset: offset)),
                  onDone: () => setState(() => _adjusting = null),
                )
              : null,
        );
      },
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onSearch, required this.onPaste});

  final VoidCallback onSearch;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const Text(
            'Esta canción aún no tiene letra.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onSearch,
            icon: const Icon(Icons.search),
            label: const Text('Buscar en LRCLIB'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onPaste,
            icon: const Icon(Icons.content_paste),
            label: const Text('Pegar letra o traducción'),
          ),
        ],
      ),
    ),
  );
}

class _LyricsView extends StatefulWidget {
  const _LyricsView({
    super.key,
    required this.lines,
    required this.translation,
    required this.offset,
    required this.player,
    required this.adjusting,
    required this.onOffset,
  });

  final List<LyricLine> lines;
  final List<LyricLine> translation;
  final Duration offset;
  final MusicPlayer player;
  final bool adjusting;
  final ValueChanged<Duration> onOffset;

  @override
  State<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<_LyricsView> {
  static const _resumeAfter = Duration(seconds: 4);

  late final _paired = pairTranslation(widget.lines, widget.translation);
  late final _keys = [for (final _ in widget.lines) GlobalKey()];
  late final StreamSubscription<Duration> _position;

  late bool _showTranslation = widget.lines.isEmpty;
  int _active = -1;
  DateTime _touched = DateTime(0);

  /// Hay dos textos que no se pueden emparejar: se ve uno u otro.
  bool get _separate =>
      _paired == null &&
      widget.lines.isNotEmpty &&
      widget.translation.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _position = widget.player.positionStream.listen(_follow);
    _follow(widget.player.position);
  }

  @override
  void didUpdateWidget(_LyricsView old) {
    super.didUpdateWidget(old);
    if (old.offset != widget.offset) _follow(widget.player.position);
  }

  @override
  void dispose() {
    _position.cancel();
    super.dispose();
  }

  void _follow(Duration position) {
    final active = activeLine(widget.lines, position - widget.offset);
    if (active == _active) return;
    setState(() => _active = active);
    WidgetsBinding.instance.addPostFrameCallback((_) => _center());
  }

  void _center() {
    if (!mounted || _active < 0) return;
    if (DateTime.now().difference(_touched) < _resumeAfter) return;
    final line = _keys[_active].currentContext;
    if (line == null) return;
    Scrollable.ensureVisible(
      line,
      alignment: .4,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  void _tap(Duration time) {
    if (widget.adjusting) {
      widget.onOffset(widget.player.position - time);
    } else {
      final target = time + widget.offset;
      widget.player.seek(target.isNegative ? Duration.zero : target);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (_separate)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Original')),
              ButtonSegment(value: true, label: Text('Traducción')),
            ],
            selected: {_showTranslation},
            onSelectionChanged: (s) =>
                setState(() => _showTranslation = s.single),
          ),
        ),
      Expanded(
        child: NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (n.direction != ScrollDirection.idle) _touched = DateTime.now();
            return false;
          },
          child: SingleChildScrollView(
            key: ValueKey(_showTranslation),
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 160),
            child: Narrow(
              maxWidth: 720,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _showTranslation
                    ? [
                        for (final line in widget.translation)
                          _Line(text: line.text),
                      ]
                    : [
                        for (final (i, line) in widget.lines.indexed)
                          _Line(
                            key: _keys[i],
                            text: line.text,
                            translation: _paired?[i] ?? '',
                            state: line.time == null
                                ? _LineState.plain
                                : i == _active
                                ? _LineState.active
                                : _LineState.waiting,
                            onTap: line.time == null
                                ? null
                                : () => _tap(line.time!),
                          ),
                      ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

enum _LineState { plain, waiting, active }

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.text,
    this.translation = '',
    this.state = _LineState.plain,
    this.onTap,
  });

  final String text;
  final String translation;
  final _LineState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox(height: 24);
    final active = state == _LineState.active;
    return Semantics(
      selected: active,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: TextStyle(
                  fontSize: 20,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: switch (state) {
                    _LineState.active => context.accentColor,
                    _LineState.waiting => context.mutedColor,
                    _LineState.plain => null,
                  },
                ),
              ),
              if (translation.isNotEmpty)
                Text(
                  translation,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.35,
                    color: active ? null : context.mutedColor,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdjustBar extends StatelessWidget {
  const _AdjustBar({
    required this.offset,
    required this.onOffset,
    required this.onDone,
  });

  static const _step = Duration(milliseconds: 500);

  final Duration offset;
  final ValueChanged<Duration> onOffset;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final seconds = (offset.inMilliseconds / 1000)
        .toStringAsFixed(1)
        .replaceAll('.', ',');
    return Material(
      color: context.surfaceColor,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Toca la línea que está sonando ahora.'),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Adelantar la letra medio segundo',
                    onPressed: () => onOffset(offset - _step),
                    icon: const Icon(Icons.remove),
                  ),
                  Text('${offset > Duration.zero ? '+' : ''}$seconds s'),
                  IconButton(
                    tooltip: 'Atrasar la letra medio segundo',
                    onPressed: () => onOffset(offset + _step),
                    icon: const Icon(Icons.add),
                  ),
                  const Spacer(),
                  FilledButton(onPressed: onDone, child: const Text('Listo')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
