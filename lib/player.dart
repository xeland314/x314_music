import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'native.dart';
import 'play_order.dart';
import 'song.dart';

/// Reproductor: lo manejan por igual la app, la notificación, los auriculares
/// y el widget.
class MusicPlayer extends BaseAudioHandler with SeekHandler {
  MusicPlayer(this._prefs, this._library, this._native);

  static const _saveEvery = Duration(seconds: 10);

  /// Máximo entre dos pulsaciones del auricular para contarlas como una doble.
  static const _doubleClick = Duration(milliseconds: 500);

  final SharedPreferences _prefs;
  final Library _library;
  final Native _native;
  final _player = AudioPlayer(maxSkipsOnError: 3);

  List<String> _paths = [];
  var _order = PlayOrder();
  bool _loading = false;
  Timer? _sleepTimer;
  Timer? _clickTimer;

  /// Canción en curso (ruta), o null si no hay cola.
  final current = ValueNotifier<String?>(null);

  /// Playlist de la que salió la cola.
  final source = ValueNotifier<String>('');

  /// Hora a la que se apagará la música, si hay temporizador.
  final sleepAt = ValueNotifier<DateTime?>(null);

  Stream<bool> get playingStream => _player.playingStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get shuffleStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopStream => _player.loopModeStream;
  bool get playing => _player.playing;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  bool get shuffling => _player.shuffleModeEnabled;
  LoopMode get loop => _player.loopMode;

  /// Rutas de la cola, en el orden en que suenan (barajadas, si es aleatorio).
  List<String> get queuePaths => _queueOf(_player.sequenceState);
  Stream<List<String>> get queueStream =>
      _player.sequenceStateStream.map(_queueOf);

  List<String> _queueOf(SequenceState state) => state.shuffleModeEnabled
      ? [
          for (final i in state.shuffleIndices)
            if (i < _paths.length) _paths[i],
        ]
      : [..._paths];

  /// La que sonará al acabar la actual; null si no hay o si esta se repite.
  String? get nextPath {
    if (loop == LoopMode.one) return null;
    final queue = queuePaths;
    final at = queue.indexOf(current.value ?? '');
    if (at < 0 || queue.length < 2) return null;
    if (at + 1 < queue.length) return queue[at + 1];
    return loop == LoopMode.all ? queue.first : null;
  }

  Future<void> init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    await _restore();

    _player.playbackEventStream.listen(
      (_) => _publishState(),
      onError: (Object e) => debugPrint('Error de reproducción: $e'),
    );
    _player.playingStream.listen((_) {
      _publishState();
      _updateWidget();
      unawaited(_save());
    });
    _player.shuffleModeEnabledStream.listen((_) => _publishState());
    _player.loopModeStream.listen((_) => _publishState());
    _player.currentIndexStream.listen((_) => _onTrack());
    _player.durationStream.listen((_) => _publishItem());
    _player.processingStateStream.listen((state) async {
      // Al acabar la lista, queda en pausa y lista para empezar de nuevo.
      if (state == ProcessingState.completed) {
        await _player.pause();
        await _player.seek(
          Duration.zero,
          index: _player.effectiveIndices.firstOrNull,
        );
      }
    });
    _library.addListener(_publishItem);
    Timer.periodic(_saveEvery, (_) {
      if (_player.playing) unawaited(_save());
    });
    if (Platform.isLinux) {
      // Los controles de Linux leen la última posición publicada, sin sumarle
      // el tiempo transcurrido como hace Android.
      Timer.periodic(const Duration(seconds: 1), (_) {
        if (_player.playing) _publishState();
      });
    }
    await _native.listenWidget(_onWidgetAction);
  }

  /// Reproduce [playlist] desde [start]; sin él, empieza por la primera, o por
  /// una al azar si [shuffle].
  Future<void> playList(Playlist playlist, {Song? start, bool? shuffle}) async {
    final songs = playlist.songs;
    if (songs.isEmpty) return;
    if (shuffle != null) await _player.setShuffleModeEnabled(shuffle);
    final index = start != null
        ? songs.indexWhere((s) => s.path == start.path)
        : (shuffle ?? false)
        ? DateTime.now().microsecondsSinceEpoch % songs.length
        : 0;
    source.value = playlist.name;
    await _load(songs, index < 0 ? 0 : index, Duration.zero);
    await play();
  }

  /// Salta a una canción de la cola sin alterar el orden.
  Future<void> playQueued(String path) async {
    final index = _paths.indexOf(path);
    if (index < 0) return;
    if (path != current.value) {
      await _player.seek(Duration.zero, index: index);
    }
    await play();
  }

  /// Lleva una canción de la cola al puesto [to]. La playlist no cambia.
  Future<void> moveQueued(String path, int to) async {
    final from = _paths.indexOf(path);
    if (_loading || from < 0) return;
    if (_player.shuffleModeEnabled) {
      await _setOrder(
        [..._player.shuffleIndices]
          ..remove(from)
          ..insert(to, from),
      );
    } else {
      _paths.insert(to, _paths.removeAt(from));
      await _player.moveAudioSource(from, to);
    }
    await _save();
  }

  /// Quita una canción de la cola, salvo la que suena. No borra el archivo ni
  /// cambia la playlist.
  Future<void> removeQueued(String path) async {
    final index = _paths.indexOf(path);
    if (_loading || index < 0 || path == current.value) return;
    _paths.removeAt(index);
    await _player.removeAudioSourceAt(index);
    await _save();
  }

  /// Orden al azar que empieza por la canción [first].
  List<int> _shuffled(int first) => [
    first,
    ...[
      for (var i = 0; i < _paths.length; i++)
        if (i != first) i,
    ]..shuffle(),
  ];

  /// Fija el orden aleatorio. AudioPlayer.shuffle() no sirve: en Android, el
  /// orden nuevo no llega al reproductor y sonaría otra canción que la que se
  /// muestra. Mover una canción a su mismo sitio sí lo envía.
  Future<void> _setOrder(List<int> order) async {
    _order.next = order;
    await _player.moveAudioSource(0, 0);
  }

  Future<void> toggle() => _player.playing ? pause() : play();

  /// Botón de los auriculares: una pulsación pausa o reanuda; dos seguidas pasan
  /// a la siguiente. La primera actúa al momento, sin esperar a la segunda.
  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    final second = _clickTimer?.isActive ?? false;
    _clickTimer?.cancel();
    if (button != MediaButton.media) return super.click(button);
    if (!second) {
      _clickTimer = Timer(_doubleClick, () {});
      return toggle();
    }
    await skipToNext();
    await play();
  }

  @override
  Future<void> play() async {
    if (_paths.isEmpty) return;
    // just_audio no completa play() hasta que la reproducción se detiene.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.seekToNext();

  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> stop() async {
    await _player.pause();
    await _save();
    setSleep(null);
    await _player.stop();
    await super.stop();
  }

  /// Guarda la cola y la posición; para cuando se cierra la ventana.
  Future<void> saveSession() => _save();

  @override
  Future<void> onTaskRemoved() async {
    // Cerrar la app no corta la música; si estaba en pausa, libera el servicio.
    if (!_player.playing) await stop();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    if (enabled && _paths.isNotEmpty) {
      await _setOrder(_shuffled(_player.currentIndex ?? 0));
    }
    await _player.setShuffleModeEnabled(enabled);
    await _save();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await _player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      _ => LoopMode.all,
    });
    await _save();
  }

  void setSleep(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepAt.value = null;
    if (after == null) return;
    sleepAt.value = DateTime.now().add(after);
    _sleepTimer = Timer(after, () {
      sleepAt.value = null;
      unawaited(pause());
    });
  }

  Future<void> _onWidgetAction(String action) => switch (action) {
    'next' => skipToNext(),
    'previous' => skipToPrevious(),
    _ => toggle(),
  };

  /// [queue] es el orden aleatorio guardado; sin él, se baraja de nuevo.
  Future<void> _load(
    List<Song> songs,
    int index,
    Duration position, {
    List<String> queue = const [],
  }) async {
    _loading = true;
    try {
      _paths = [for (final s in songs) s.path];
      final order = {
        for (final path in queue)
          if (_paths.indexOf(path) case final i when i >= 0) i,
      };
      _order = PlayOrder()
        ..next = order.length == _paths.length ? [...order] : _shuffled(index);
      await _player.setAudioSources(
        [for (final s in songs) AudioSource.uri(Uri.parse(s.uri))],
        initialIndex: index,
        initialPosition: position,
        shuffleOrder: _order,
      );
    } on PlayerException catch (e) {
      debugPrint('No se pudo abrir la canción: $e');
    } on PlayerInterruptedException {
      // Se eligió otra canción antes de que esta terminara de cargar.
    } finally {
      _loading = false;
    }
    _onTrack();
  }

  void _onTrack() {
    final index = _player.currentIndex;
    if (_loading || index == null || index >= _paths.length) return;
    current.value = _paths[index];
    _publishItem();
    unawaited(_save());
  }

  void _publishItem() {
    final path = current.value;
    final song = path == null ? null : _library[path];
    if (song == null) return;
    final item = MediaItem(
      id: song.path,
      title: song.title,
      artist: song.artist.isEmpty ? null : song.artist,
      album: source.value,
      duration: _player.duration,
    );
    final old = mediaItem.value;
    mediaItem.add(item);
    if (old?.id != item.id ||
        old?.title != item.title ||
        old?.artist != item.artist) {
      _updateWidget();
    }
  }

  void _updateWidget() {
    final item = mediaItem.value;
    unawaited(
      _native.updateWidget(
        title: item?.title,
        subtitle: item?.artist ?? item?.album,
        playing: _player.playing,
      ),
    );
  }

  void _publishState() {
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          _player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          // "completed" quitaría la notificación; aquí solo rebobina.
          ProcessingState.ready ||
          ProcessingState.completed => AudioProcessingState.ready,
        },
        playing: _player.playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _player.currentIndex,
        shuffleMode: _player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  Future<void> _save() async {
    if (_loading || _paths.isEmpty) return;
    await _prefs.setString(
      'session',
      jsonEncode({
        'paths': _paths,
        if (_player.shuffleModeEnabled) 'queue': queuePaths,
        'current': current.value,
        'position': _player.position.inMilliseconds,
        'source': source.value,
        'shuffle': _player.shuffleModeEnabled,
        'loop': _player.loopMode.name,
      }),
    );
  }

  Future<void> _restore() async {
    final raw = _prefs.getString('session');
    if (raw == null) return;
    final saved = jsonDecode(raw) as Map<String, dynamic>;
    await _player.setLoopMode(LoopMode.values.byName(saved['loop'] as String));
    await _player.setShuffleModeEnabled(saved['shuffle'] as bool);
    source.value = saved['source'] as String;

    final songs = [
      for (final p in (saved['paths'] as List).cast<String>()) ?_library[p],
    ];
    if (songs.isEmpty) return;
    final index = songs.indexWhere((s) => s.path == saved['current']);
    await _load(
      songs,
      index < 0 ? 0 : index,
      index < 0
          ? Duration.zero
          : Duration(milliseconds: saved['position'] as int),
      queue: [...?(saved['queue'] as List?)?.cast<String>()],
    );
  }
}
