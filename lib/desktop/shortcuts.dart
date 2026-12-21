import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../player.dart';

/// Teclado: espacio (pausa), Ctrl+←/→ (anterior/siguiente) y Esc (volver).
class DesktopShortcuts extends StatelessWidget {
  const DesktopShortcuts({
    super.key,
    required this.player,
    required this.navigator,
    required this.child,
  });

  final MusicPlayer player;
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) => _onKey(event),
    child: child,
  );

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus?.context;
    // Al escribir, las teclas son del texto.
    if (focused?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored;
    }
    final control = HardwareKeyboard.instance.isControlPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space
          // Con Tab en un botón, espacio lo pulsa.
          when focused == null ||
              Actions.maybeFind<ActivateIntent>(focused) == null:
        player.toggle();
      case LogicalKeyboardKey.arrowRight when control:
        player.skipToNext();
      case LogicalKeyboardKey.arrowLeft when control:
        player.skipToPrevious();
      case LogicalKeyboardKey.escape:
        navigator.currentState?.maybePop();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }
}
