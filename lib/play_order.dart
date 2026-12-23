import 'package:just_audio/just_audio.dart';

/// Orden aleatorio de la cola. Solo lo decide la app, con [next].
class PlayOrder extends DefaultShuffleOrder {
  List<int>? _next;

  /// Orden que quedará tras el próximo cambio en la cola.
  set next(List<int> order) => _next = order;

  /// just_audio baraja en cada carga, también al reanudar tras detener: se
  /// perdería el orden que se está mostrando.
  @override
  void shuffle({int? initialIndex}) {}

  @override
  void insert(int index, int count) {
    final next = _next;
    _next = null;
    if (next == null) return super.insert(index, count);
    indices
      ..clear()
      ..addAll(next);
  }
}
