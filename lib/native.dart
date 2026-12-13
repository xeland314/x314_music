import 'package:flutter/services.dart';

typedef Video = ({String uri, String name});

/// Puente con Android: carpeta elegida (SAF), importación y widget de inicio.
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

  /// Si la carpeta se eligió con permiso para guardar canciones en ella.
  Future<bool> canWrite(String uri) async =>
      await _channel.invokeMethod<bool>('canWrite', uri) ?? false;

  /// Videos elegidos por el usuario; vacío si cancela.
  Future<List<Video>> pickVideos() async {
    final videos = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'pickVideos',
    );
    return [
      for (final v in videos ?? const <Map<Object?, Object?>>[])
        (uri: v['uri']! as String, name: v['name']! as String),
    ];
  }

  /// Guarda el audio de [video] en [folder], relativa a [tree]. Lanza
  /// [PlatformException]: exists, no_audio, unsupported o import_failed.
  Future<void> importVideo(
    Video video, {
    required String tree,
    required String folder,
  }) => _channel.invokeMethod<void>('importVideo', {
    'uri': video.uri,
    'name': video.name,
    'tree': tree,
    'folder': folder,
  });

  /// Pide dónde guardar un archivo nuevo; null si cancela.
  Future<String?> createFile(String name) =>
      _channel.invokeMethod<String>('createFile', name);

  /// Pide un archivo existente; null si cancela.
  Future<String?> pickFile() => _channel.invokeMethod<String>('pickFile');

  Future<void> writeText(String uri, String text) =>
      _channel.invokeMethod<void>('writeText', {'uri': uri, 'text': text});

  Future<String> readText(String uri) async =>
      (await _channel.invokeMethod<String>('readText', uri))!;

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
