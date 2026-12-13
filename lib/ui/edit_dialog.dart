import 'package:flutter/material.dart';

import '../library.dart';
import '../song.dart';

Future<void> showEditDialog(BuildContext context, Library library, Song song) =>
    showDialog<void>(
      context: context,
      builder: (_) => _EditDialog(library: library, song: song),
    );

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.library, required this.song});

  final Library library;
  final Song song;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _title = TextEditingController(text: widget.song.title);
  late final _artist = TextEditingController(text: widget.song.artist);

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  void _swap() {
    final title = _title.text;
    _title.text = _artist.text;
    _artist.text = title;
  }

  void _close(SongNames? names) {
    widget.library.rename(widget.song.path, names);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Editar canción'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Título'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _artist,
            decoration: const InputDecoration(labelText: 'Artista'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _swap,
            icon: const Icon(Icons.swap_vert),
            label: const Text('Intercambiar'),
          ),
          const SizedBox(height: 8),
          Text(
            'Archivo: ${widget.song.fileName}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => _close(null), child: const Text('Restaurar')),
      ValueListenableBuilder(
        valueListenable: _title,
        builder: (_, title, _) => FilledButton(
          onPressed: title.text.trim().isEmpty
              ? null
              : () => _close(
                  SongNames(
                    title: title.text.trim(),
                    artist: _artist.text.trim(),
                  ),
                ),
          child: const Text('Guardar'),
        ),
      ),
    ],
  );
}
