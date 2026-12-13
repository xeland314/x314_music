import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

@immutable
class LrcLibResult {
  const LrcLibResult({
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.lyrics,
    required this.synced,
  });

  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String lyrics;
  final bool synced;

  /// LRCLIB da por buena una diferencia de hasta 2 segundos.
  bool matches(Duration? length) =>
      length != null &&
      (duration - length).abs() <= const Duration(milliseconds: 2500);
}

/// Mensaje que se puede mostrar tal cual.
class LrcLibException implements Exception {
  const LrcLibException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Buscador de https://lrclib.net/docs, una base de letras comunitaria.
class LrcLib {
  LrcLib([http.Client? client]) : _client = client ?? http.Client();

  static const _userAgent = 'LocalMusicPlayer/1.2.0';
  static const _timeout = Duration(seconds: 20);

  // Compartida: la espera que pide el servidor vale para toda la app.
  static DateTime? _blockedUntil;

  final http.Client _client;

  /// Hasta 20 resultados con letra; primero los que duran como [length].
  Future<List<LrcLibResult>> search(String query, {Duration? length}) async {
    _checkBlocked();
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.https('lrclib.net', '/api/search', {'q': query}),
            headers: {'User-Agent': _userAgent},
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const LrcLibException('LRCLIB tardó demasiado en responder.');
    } on Exception {
      throw const LrcLibException(
        'No se pudo conectar con LRCLIB. Revisa tu conexión a internet.',
      );
    }
    if (response.statusCode == 429 || response.statusCode == 503) {
      final wait = int.tryParse(response.headers['retry-after'] ?? '') ?? 30;
      _blockedUntil = DateTime.now().add(Duration(seconds: wait));
      _checkBlocked();
    }
    if (response.statusCode != 200) {
      throw LrcLibException(
        'LRCLIB respondió con un error (${response.statusCode}).',
      );
    }
    final List<LrcLibResult> results;
    try {
      final records = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      results = [
        for (final r in records.cast<Map<String, dynamic>>()) ?_parse(r),
      ];
    } on Object {
      throw const LrcLibException(
        'LRCLIB envió una respuesta que no entiendo.',
      );
    }
    return [
      ...results.where((r) => r.matches(length)),
      ...results.where((r) => !r.matches(length)),
    ];
  }

  void close() => _client.close();

  @visibleForTesting
  static void resetBlock() => _blockedUntil = null;

  static void _checkBlocked() {
    final left = _blockedUntil?.difference(DateTime.now());
    if (left == null || left <= Duration.zero) return;
    throw LrcLibException(
      'LRCLIB está ocupado. Espera ${left.inSeconds + 1} s y vuelve a buscar.',
    );
  }

  static LrcLibResult? _parse(Map<String, dynamic> record) {
    final synced = record['syncedLyrics'] as String? ?? '';
    final plain = record['plainLyrics'] as String? ?? '';
    if (synced.isEmpty && plain.isEmpty) return null; // instrumental
    return LrcLibResult(
      title: record['trackName'] as String? ?? '',
      artist: record['artistName'] as String? ?? '',
      album: record['albumName'] as String? ?? '',
      duration: Duration(
        milliseconds: ((record['duration'] as num? ?? 0) * 1000).round(),
      ),
      lyrics: synced.isEmpty ? plain : synced,
      synced: synced.isNotEmpty,
    );
  }
}
