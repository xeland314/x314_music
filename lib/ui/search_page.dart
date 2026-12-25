import 'package:flutter/material.dart';

import '../library.dart';
import '../player.dart';
import 'mini_player.dart';
import 'playlist_page.dart';
import 'theme.dart';

/// Busca en toda la música. Al tocar un resultado suena su carpeta desde ahí.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.library, required this.player});

  final Library library;
  final MusicPlayer player;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.library,
      widget.player.current,
      _query,
    ]),
    builder: (context, _) {
      final found = widget.library.search(_query.text);
      return Scaffold(
        appBar: AppBar(
          title: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(
              hintText: 'Título, artista o playlist',
              border: InputBorder.none,
            ),
          ),
          actions: [
            if (_query.text.isNotEmpty)
              IconButton(
                tooltip: 'Borrar búsqueda',
                onPressed: _query.clear,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        body: found.isEmpty && _query.text.trim().isNotEmpty
            ? Center(
                child: Text(
                  'Ninguna canción coincide.',
                  style: TextStyle(color: context.mutedColor),
                ),
              )
            : Narrow(
                child: ListView.builder(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: found.length,
                  itemBuilder: (_, i) => SongTile(
                    song: found[i],
                    list: widget.library.folderOf(found[i]),
                    library: widget.library,
                    player: widget.player,
                    showFolder: true,
                  ),
                ),
              ),
        bottomNavigationBar: MiniPlayer(
          library: widget.library,
          player: widget.player,
        ),
      );
    },
  );
}
