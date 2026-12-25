import 'package:flutter/material.dart';

const background = Color(0xFF14121A);
const accent = Color(0xFFFFB454);

const _dark = (
  background: background,
  surface: Color(0xFF211D2B),
  text: Color(0xFFF3EEF8),
  muted: Color(0xFFA9A0B8),
  accent: accent,
  onAccent: background,
);

/// El naranja del oscuro no se lee sobre un fondo claro: aquí es más intenso.
const _light = (
  background: Color(0xFFFBF8FD),
  surface: Color(0xFFEFEAF5),
  text: Color(0xFF1D1926),
  muted: Color(0xFF635A72),
  accent: Color(0xFF8F5200),
  onAccent: Colors.white,
);

ThemeData buildTheme(Brightness brightness) {
  final palette = brightness == Brightness.dark ? _dark : _light;
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
      .copyWith(
        primary: palette.accent,
        onPrimary: palette.onAccent,
        surface: palette.background,
        // El menú: en claro, el tono generado desentona con el resto.
        surfaceContainer: brightness == Brightness.light
            ? palette.surface
            : null,
        surfaceContainerHigh: palette.surface,
        surfaceContainerLow: palette.surface,
        onSurface: palette.text,
        onSurfaceVariant: palette.muted,
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      scrolledUnderElevation: 0,
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.only(left: 20, right: 8),
    ),
  );
}

/// Colores del tema en uso.
extension ThemeColors on BuildContext {
  ColorScheme get _scheme => Theme.of(this).colorScheme;
  Color get accentColor => _scheme.primary;
  Color get mutedColor => _scheme.onSurfaceVariant;
  Color get surfaceColor => _scheme.surfaceContainerHigh;
}

/// Corazón de las favoritas.
Color favoriteColor(Brightness brightness) => brightness == Brightness.dark
    ? colorFor('Favoritos')
    : const Color(0xFFD0304C);

/// Color propio de cada playlist, siempre el mismo para el mismo nombre.
Color colorFor(String name) {
  if (name == 'Favoritos') return const Color(0xFFFF6B81);
  if (name == 'Todas') return accent;
  var hash = 0;
  for (final unit in name.codeUnits) {
    hash = (hash * 37 + unit) & 0x7fffffff;
  }
  return HSLColor.fromAHSL(1, (hash * 67 % 360).toDouble(), .62, .66).toColor();
}

/// Etiqueta de vinilo: hace de portada, porque los archivos no traen ninguna.
class Cover extends StatelessWidget {
  const Cover({super.key, required this.name, required this.size});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .08),
    child: CustomPaint(
      size: Size.square(size),
      painter: _VinylPainter(colorFor(name)),
    ),
  );
}

class _VinylPainter extends CustomPainter {
  const _VinylPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final center = Offset(side * .62, side * .6);
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    canvas.drawCircle(center, side * .56, Paint()..color = background);
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * .006
      ..color = color.withValues(alpha: .28);
    for (var r = .28; r < .54; r += .05) {
      canvas.drawCircle(center, side * r, groove);
    }
    canvas.drawCircle(center, side * .2, Paint()..color = color);
    canvas.drawCircle(center, side * .035, Paint()..color = background);
  }

  @override
  bool shouldRepaint(_VinylPainter old) => old.color != color;
}

/// Evita que el contenido se estire de lado a lado en una ventana ancha.
class Narrow extends StatelessWidget {
  const Narrow({super.key, this.maxWidth = 900, required this.child});

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

String formatDuration(Duration d) {
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$seconds';
  final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
  return '${d.inHours}:$minutes:$seconds';
}

String countSongs(int n) => n == 1 ? '1 canción' : '$n canciones';
