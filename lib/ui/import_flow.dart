import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library.dart';
import 'theme.dart';

/// Pide los videos y la playlist de destino, importa y cuenta cómo fue.
Future<void> importVideos(BuildContext context, Library library) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (!await library.canImport()) {
      if (!context.mounted || !await _explainAccess(context)) return;
      await library.pickFolder();
      if (!await library.canImport()) return;
    }
    final videos = await library.pickVideos();
    if (videos.isEmpty || !context.mounted) return;
    final folder = await showDialog<String>(
      context: context,
      builder: (_) => _FolderDialog(library: library, count: videos.length),
    );
    if (folder == null) return;

    final result = await library.importVideos(videos, folder);
    final summary = result.added == 1
        ? 'Se añadió 1 canción a $folder'
        : 'Se añadieron ${result.added} canciones a $folder';
    if (result.skipped.isEmpty || !context.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(summary)));
    } else {
      await _showSkipped(context, summary, result);
    }
  } on PlatformException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
  }
}

Future<bool> _explainAccess(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permiso para guardar'),
        content: const Text(
          'Para guardar canciones, vuelve a elegir tu carpeta de música y '
          'permite el acceso. Solo hace falta una vez; tus favoritos y nombres '
          'editados se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Elegir carpeta'),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _showSkipped(
  BuildContext context,
  String summary,
  ImportResult result,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(result.added == 0 ? 'No se añadió ninguna canción' : summary),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final s in result.skipped)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(s.reason),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cerrar'),
      ),
    ],
  ),
);

Iterable<Playlist> _withAlbums(List<Playlist> folders) =>
    folders.expand((f) => [f, ..._withAlbums(f.albums)]);

class _FolderDialog extends StatefulWidget {
  const _FolderDialog({required this.library, required this.count});

  final Library library;
  final int count;

  @override
  State<_FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<_FolderDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Guardar ${countSongs(widget.count)} en…'),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final p in _withAlbums(widget.library.folders))
            if (p.path.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.only(
                  left: 24.0 * '/'.allMatches(p.path).length,
                ),
                leading: Cover(name: p.name, size: 40),
                title: Text(p.name),
                onTap: () => Navigator.of(context).pop(p.path),
              ),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Playlist nueva',
              helperText: 'Para un álbum: Artista/Álbum',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      ValueListenableBuilder(
        valueListenable: _name,
        builder: (context, value, _) {
          final parts = [
            for (final part in value.text.split('/'))
              if (part.trim() case final name when name.isNotEmpty) name,
          ];
          return FilledButton(
            // Una carpeta que empieza por punto quedaría oculta.
            onPressed: parts.isEmpty || parts.any((n) => n.startsWith('.'))
                ? null
                : () => Navigator.of(context).pop(parts.join('/')),
            child: const Text('Crear'),
          );
        },
      ),
    ],
  );
}
