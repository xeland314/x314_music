import 'package:flutter/material.dart';

import '../lrclib.dart';
import '../lyrics.dart';
import '../song.dart';
import 'theme.dart';

/// Busca en LRCLIB y asigna a [song] la letra que se elija.
class LyricsSearchPage extends StatefulWidget {
  const LyricsSearchPage({
    super.key,
    required this.song,
    required this.store,
    this.length,
    this.api,
  });

  final Song song;
  final LyricsStore store;

  /// Duración del archivo, para señalar la versión que cuadra.
  final Duration? length;
  final LrcLib? api;

  @override
  State<LyricsSearchPage> createState() => _LyricsSearchPageState();
}

class _LyricsSearchPageState extends State<LyricsSearchPage> {
  late final _api = widget.api ?? LrcLib();
  late final _query = TextEditingController(
    text: '${widget.song.title} ${widget.song.artist}'.trim(),
  );
  late Future<List<LrcLibResult>> _results = _find();

  Future<List<LrcLibResult>> _find() =>
      _api.search(_query.text.trim(), length: widget.length);

  void _search() {
    if (_query.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _results = _find();
    });
  }

  Future<void> _preview(LrcLibResult result) async {
    final use = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Preview(result: result),
    );
    if (use != true || !mounted) return;
    // La traducción que ya hubiera se conserva.
    await widget.store.save(
      widget.song.path,
      widget.store[widget.song.path].copyWith(
        original: result.lyrics,
        offset: Duration.zero,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _query.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Buscar letra')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Título y artista',
              helperText: 'LRCLIB es una base comunitaria: revisa la letra.',
              suffixIcon: IconButton(
                tooltip: 'Buscar',
                onPressed: _search,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _Message('${snapshot.error}', onRetry: _search);
              }
              final results = snapshot.data!;
              if (results.isEmpty) {
                return const _Message(
                  'No hay letras para esa búsqueda. Prueba solo con el título, '
                  'o con el nombre en su idioma original.',
                );
              }
              return ListView.builder(
                itemCount: results.length,
                itemBuilder: (_, i) => _ResultTile(
                  result: results[i],
                  matches: results[i].matches(widget.length),
                  onTap: () => _preview(results[i]),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.result,
    required this.matches,
    required this.onTap,
  });

  final LrcLibResult result;
  final bool matches;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
    title: Text(result.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      [
        result.artist,
        if (result.album.isNotEmpty && result.album != 'null') result.album,
        result.synced ? 'Sincronizada' : 'Sin tiempos',
      ].join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatDuration(result.duration),
          style: TextStyle(
            fontSize: 14,
            color: matches ? context.accentColor : context.mutedColor,
          ),
        ),
        if (matches)
          Text(
            'Coincide',
            style: TextStyle(fontSize: 12, color: context.accentColor),
          ),
      ],
    ),
    onTap: onTap,
  );
}

class _Preview extends StatelessWidget {
  const _Preview({required this.result});

  final LrcLibResult result;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              result.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Text(
                parseLyrics(result.lyrics).map((l) => l.text).join('\n'),
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Usar esta letra'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.message, {this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ],
      ),
    ),
  );
}
