import 'package:flutter/material.dart';

import '../lyrics.dart';
import '../song.dart';

/// Pegar o corregir a mano la letra y su traducción.
class LyricsEditorPage extends StatefulWidget {
  const LyricsEditorPage({super.key, required this.song, required this.store});

  final Song song;
  final LyricsStore store;

  @override
  State<LyricsEditorPage> createState() => _LyricsEditorPageState();
}

class _LyricsEditorPageState extends State<LyricsEditorPage> {
  late final _old = widget.store[widget.song.path];
  late final _original = TextEditingController(text: _old.original);
  late final _translation = TextEditingController(text: _old.translation);

  bool get _changed =>
      _original.text != _old.original || _translation.text != _old.translation;

  @override
  void dispose() {
    _original.dispose();
    _translation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await widget.store.save(
      widget.song.path,
      _old.copyWith(original: _original.text, translation: _translation.text),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Salir sin guardar?'),
        content: const Text('Se perderá lo que pegaste o cambiaste.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Seguir editando'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_original, _translation]),
    builder: (context, _) {
      final original = countSung(parseLyrics(_original.text));
      final translation = countSung(parseLyrics(_translation.text));
      return PopScope(
        canPop: !_changed,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _confirmDiscard();
        },
        child: DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: Text(widget.song.title, overflow: TextOverflow.ellipsis),
              actions: [
                TextButton(
                  onPressed: _changed ? _save : null,
                  child: const Text('Guardar'),
                ),
              ],
              bottom: TabBar(
                tabs: [
                  Tab(text: 'Original ($original)'),
                  Tab(text: 'Traducción ($translation)'),
                ],
              ),
            ),
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: TabBarView(
                      children: [
                        _Field(
                          controller: _original,
                          hint:
                              'Pega aquí la letra. Si trae tiempos '
                              '([01:23.45]), avanzará con la canción.',
                        ),
                        _Field(
                          controller: _translation,
                          hint: 'Pega aquí la traducción.',
                        ),
                      ],
                    ),
                  ),
                  if (original > 0 && translation > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Text(
                        original == translation
                            ? 'Se verá cada línea con su traducción.'
                            : 'No tienen las mismas líneas ($original y '
                                  '$translation): se verán por separado.',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint});

  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    expands: true,
    maxLines: null,
    textAlignVertical: TextAlignVertical.top,
    keyboardType: TextInputType.multiline,
    style: const TextStyle(fontSize: 16, height: 1.5),
    decoration: InputDecoration(
      hintText: hint,
      hintMaxLines: 4,
      border: InputBorder.none,
      contentPadding: const EdgeInsets.all(20),
    ),
  );
}
