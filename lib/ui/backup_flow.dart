import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../backup.dart';
import '../library.dart';

Future<void> saveBackup(BuildContext context, Library library) =>
    _run(context, () async {
      final backup = await library.backup();
      if (backup.isEmpty) {
        return 'Aún no hay favoritos, nombres editados ni letras que guardar.';
      }
      return await library.exportBackup(backup)
          ? 'Copia guardada: ${_describe(backup)}'
          : null;
    });

Future<void> restoreBackup(BuildContext context, Library library) =>
    _run(context, () async {
      final backup = await library.pickBackup();
      if (backup == null || !context.mounted) return null;
      final missing = backup.paths.where((p) => library[p] == null).length;
      final restore = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Restaurar esta copia?'),
          content: SingleChildScrollView(
            child: Text(
              [
                'Contiene ${_describe(backup)}.',
                'Se suma a lo que ya tienes. Si una canción tiene nombre '
                    'editado o letra en los dos sitios, queda lo de la copia.',
                if (missing > 0)
                  '$missing de sus ${backup.paths.length} canciones no están '
                      'en tu carpeta con el mismo nombre; sus datos aparecerán '
                      'si las añades.',
              ].join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Restaurar'),
            ),
          ],
        ),
      );
      if (restore != true) return null;
      await library.restore(backup);
      return 'Copia restaurada: ${_describe(backup)}';
    });

/// Ejecuta [action] y muestra el mensaje que devuelva, o el del error.
Future<void> _run(
  BuildContext context,
  Future<String?> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  String? message;
  try {
    message = await action();
  } on PlatformException catch (e) {
    message = e.message ?? e.code;
  } on FormatException catch (e) {
    message = e.message;
  }
  if (message != null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

String _describe(Backup b) => [
  _count(b.favorites.length, 'favorito', 'favoritos'),
  _count(b.edits.length, 'nombre editado', 'nombres editados'),
  _count(b.lyrics.length, 'letra', 'letras'),
].join(', ');

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
