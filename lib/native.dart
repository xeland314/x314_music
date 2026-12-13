import 'package:flutter/services.dart';

/// Puente con Android: carpeta elegida (SAF) y widget de inicio.
class Native {
  static const _channel = MethodChannel('x314/native');

  Future<String?> pickFolder() => _channel.invokeMethod<String>('pickFolder');

  Future<bool> hasAccess(String uri) async =>
      await _channel.invokeMethod<bool>('hasAccess', uri) ?? false;

  Future<List<({String path, String uri})>> listAudio(String uri) async {
    final files = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listAudio',
      uri,
    );
    return [
      for (final f in files ?? const <Map<Object?, Object?>>[])
        (path: f['path']! as String, uri: f['uri']! as String),
    ];
  }

  Future<void> updateWidget({
    String? title,
    String? subtitle,
    required bool playing,
  }) async {
    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'title': title,
        'subtitle': subtitle,
        'playing': playing,
      });
    } on MissingPluginException {
      // El sistema arrancó el servicio sin pasar por la app ni el widget.
    }
  }

  /// Atiende los botones del widget, incluidos los pulsados antes de que Dart
  /// terminara de arrancar. "wake" avisa de que hay acciones esperando.
  Future<void> listenWidget(Future<void> Function(String action) onAction) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'wake') await _drainWidget(onAction);
      if (call.method == 'widgetAction') {
        await onAction(call.arguments as String);
      }
    });
    return _drainWidget(onAction);
  }

  Future<void> _drainWidget(
    Future<void> Function(String action) onAction,
  ) async {
    try {
      final pending = await _channel.invokeListMethod<String>('ready');
      for (final action in pending ?? const <String>[]) {
        await onAction(action);
      }
    } on MissingPluginException {
      // Igual que en [updateWidget]; "wake" lo reintentará.
    }
  }
}
