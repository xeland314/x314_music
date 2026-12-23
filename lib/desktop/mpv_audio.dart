import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:media_kit/media_kit.dart';

/// Hace sonar just_audio con libmpv, porque no trae motor propio para Linux ni
/// Windows.
///
/// just_audio_media_kit no sirve: deja que mpv baraje su propia lista, y con el
/// modo aleatorio los índices dejan de ser los de just_audio (se vería una
/// canción y sonaría otra). Aquí mpv abre los archivos de uno en uno y la cola
/// se lleva en Dart.
class MpvAudio extends JustAudioPlatform {
  /// Llamar antes de crear ningún AudioPlayer. Lanza si falta libmpv.
  static void register() {
    MediaKit.ensureInitialized();
    JustAudioPlatform.instance = MpvAudio();
  }

  final _players = <String, _MpvPlayer>{};

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      _players[request.id] = _MpvPlayer(request.id);

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    await _players.remove(request.id)?.close();
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async {
    final players = [..._players.values];
    _players.clear();
    await Future.wait([for (final p in players) p.close()]);
    return DisposeAllPlayersResponse();
  }
}

class _MpvPlayer extends AudioPlayerPlatform {
  _MpvPlayer(super.id) {
    _subscriptions = [
      _mpv.stream.duration.listen((_) => _checkOpened()),
      _mpv.stream.position.listen(_onPosition),
      _mpv.stream.completed.listen((done) {
        if (done) unawaited(_onCompleted());
      }),
      _mpv.stream.error.listen(_onError),
    ];
  }

  static const _openTimeout = Duration(seconds: 10);

  /// mpv cuenta un mismo fallo en varios mensajes seguidos: se espera a que
  /// lleguen todos para no achacárselos a la canción siguiente.
  static const _errorSettle = Duration(milliseconds: 200);

  /// just_audio calcula la posición entre avisos; solo se le corrige si se
  /// aleja más que esto.
  static const _drift = Duration(milliseconds: 300);

  final _mpv = Player(
    configuration: const PlayerConfiguration(title: 'x314 music'),
  );
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  late final List<StreamSubscription<Object?>> _subscriptions;

  List<String> _files = [];
  List<int> _order = const [];
  int _index = 0;
  bool _playing = false;
  bool _shuffle = false;
  double _speed = 1;
  LoopModeMessage _loop = LoopModeMessage.off;

  ProcessingStateMessage _state = ProcessingStateMessage.idle;
  Duration _position = Duration.zero;
  DateTime _positionAt = DateTime.now();
  Duration? _duration;

  /// Destino de un salto que mpv aún no refleja en sus avisos de posición.
  ({Duration to, DateTime at})? _seeking;

  /// Apertura en curso; null si el archivo ya está listo.
  Completer<void>? _opening;
  bool _loaded = false;
  Timer? _errorTimer;
  bool _closed = false;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    final source = request.audioSourceMessage;
    final children = source is ConcatenatingAudioSourceMessage
        ? source.children
        : [source];
    _files = [
      for (final c in children)
        if (Uri.parse((c as UriAudioSourceMessage).uri) case final uri)
          uri.isScheme('file') ? uri.toFilePath() : uri.toString(),
    ];
    _setOrder(source);
    await _open(
      request.initialIndex ?? 0,
      request.initialPosition ?? Duration.zero,
      ProcessingStateMessage.loading,
    );
    return LoadResponse(duration: _duration);
  }

  /// Abre la canción [index]. Lanza [PlatformException] si no se puede o si
  /// otra apertura la reemplaza ("abort").
  Future<void> _open(
    int index,
    Duration position,
    ProcessingStateMessage state,
  ) async {
    _errorTimer?.cancel();
    _abortOpening();
    final opening = _opening = Completer<void>();
    // Puede fallar antes de que nadie la esté esperando.
    opening.future.ignore();
    _loaded = false;
    _index = index;
    _duration = null;
    _seeking = null;
    _setPosition(position);
    _emit(state);

    final path = _files[index];
    try {
      if (!path.contains('://') && !await File(path).exists()) {
        throw PlatformException(code: '0', message: 'No existe: $path');
      }
      _checkCurrent(opening);
      await _mpv.open(Media(path), play: false);
      _checkCurrent(opening);
      _loaded = true;
      _checkOpened();
      await opening.future.timeout(
        _openTimeout,
        onTimeout: () => throw PlatformException(
          code: '0',
          message: 'No se pudo abrir: $path',
        ),
      );
      _checkCurrent(opening);
      if (position > Duration.zero) {
        _seeking = (to: position, at: DateTime.now());
        await _mpv.seek(position);
        _checkCurrent(opening);
      }
      _opening = null;
      _setPosition(position);
      _emit(ProcessingStateMessage.ready);
      if (_playing) await _mpv.play();
    } on PlatformException catch (e) {
      if (_opening == opening) {
        _opening = null;
        // just_audio pasa a la siguiente al ver el error.
        _emit(
          ProcessingStateMessage.idle,
          error: int.tryParse(e.code) ?? 0,
          message: e.message,
        );
      }
      rethrow;
    } on AssertionError {
      // media_kit protesta así si se cierra el reproductor a mitad.
      if (_closed) throw _aborted;
      rethrow;
    }
  }

  void _abortOpening() {
    final opening = _opening;
    _opening = null;
    if (opening != null && !opening.isCompleted) {
      opening.completeError(_aborted);
    }
  }

  static final _aborted = PlatformException(
    code: 'abort',
    message: 'Se abrió otra canción',
  );

  void _checkCurrent(Completer<void> opening) {
    if (_closed || _opening != opening) throw _aborted;
  }

  void _checkOpened() {
    final duration = _mpv.state.duration;
    if (!_loaded || duration <= Duration.zero) return;
    _duration = duration;
    final opening = _opening;
    if (opening == null) {
      // Sin cabecera de duración, mpv la va afinando mientras suena.
      _emit(_state);
    } else if (!opening.isCompleted) {
      _errorTimer?.cancel();
      opening.complete();
    }
  }

  void _onError(String message) {
    final opening = _opening;
    // Un trozo dañado a mitad de canción no es motivo para cortarla.
    if (opening == null || opening.isCompleted) return;
    _errorTimer?.cancel();
    _errorTimer = Timer(_errorSettle, () {
      if (!opening.isCompleted) {
        opening.completeError(PlatformException(code: '0', message: message));
      }
    });
  }

  void _onPosition(Duration position) {
    if (_opening != null || _state != ProcessingStateMessage.ready) return;
    if (_seeking case (:final to, :final at)) {
      final landed = (position - to).abs() < const Duration(seconds: 1);
      final late = DateTime.now().difference(at) > const Duration(seconds: 1);
      if (!landed && !late) return;
      _seeking = null;
    }
    if ((position - _expected).abs() < _drift) return;
    _setPosition(position);
    _emit(_state);
  }

  Future<void> _onCompleted() async {
    if (_opening != null || _state != ProcessingStateMessage.ready) return;
    if (_loop == LoopModeMessage.one) return _restart();
    final order = _playOrder;
    final at = order.indexOf(_index) + 1;
    if (at < order.length) return _advance(order[at]);
    if (_loop == LoopModeMessage.all && order.isNotEmpty) {
      return order.length == 1 ? _restart() : _advance(order.first);
    }
    _setPosition(_duration ?? _position);
    _emit(ProcessingStateMessage.completed);
  }

  Future<void> _restart() async {
    await seek(SeekRequest(position: Duration.zero));
    if (_playing && !_closed) await _mpv.play();
  }

  Future<void> _advance(int index) async {
    try {
      // "buffering" y no "loading": con este, just_audio ignora los saltos.
      await _open(index, Duration.zero, ProcessingStateMessage.buffering);
    } on PlatformException {
      // El evento ya avisó del fallo.
    }
  }

  List<int> get _playOrder => _shuffle && _order.length == _files.length
      ? _order
      : [for (var i = 0; i < _files.length; i++) i];

  void _setOrder(AudioSourceMessage source) {
    if (source is ConcatenatingAudioSourceMessage) {
      _order = [...source.shuffleOrder];
    }
  }

  Duration get _expected => _playing && _state == ProcessingStateMessage.ready
      ? _position + DateTime.now().difference(_positionAt) * _speed
      : _position;

  void _setPosition(Duration position) {
    _position = position;
    _positionAt = DateTime.now();
  }

  void _emit(ProcessingStateMessage state, {int? error, String? message}) {
    _state = state;
    if (_closed) return;
    _events.add(
      PlaybackEventMessage(
        processingState: state,
        updateTime: _positionAt,
        updatePosition: _position,
        bufferedPosition: _duration ?? Duration.zero,
        duration: _duration,
        icyMetadata: null,
        currentIndex: _index,
        androidAudioSessionId: null,
        errorCode: error,
        errorMessage: message,
      ),
    );
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    if (!_playing) {
      _playing = true;
      _setPosition(_position);
      // Si está abriendo, empezará a sonar al terminar.
      if (_opening == null && _state == ProcessingStateMessage.ready) {
        await _mpv.play();
        _emit(_state);
      }
    }
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    if (_playing) {
      _setPosition(_expected);
      _playing = false;
      await _mpv.pause();
      _emit(_state);
    }
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    final index = request.index ?? _index;
    final position = request.position ?? Duration.zero;
    if (index != _index || _opening != null) {
      // Sin esperar: si no, un segundo salto seguido quedaría en cola.
      unawaited(
        _open(
          index,
          position,
          ProcessingStateMessage.buffering,
        ).catchError((_) {}, test: (e) => e is PlatformException),
      );
      return SeekResponse();
    }
    final wasCompleted = _state == ProcessingStateMessage.completed;
    _seeking = (to: position, at: DateTime.now());
    _setPosition(position);
    _emit(ProcessingStateMessage.ready);
    await _mpv.seek(position);
    if (wasCompleted && _playing && !_closed) await _mpv.play();
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    await _mpv.setVolume(request.volume * 100);
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    _setPosition(_expected);
    _speed = request.speed;
    await _mpv.setRate(request.speed);
    return SetSpeedResponse();
  }

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async {
    _loop = request.loopMode;
    return SetLoopModeResponse();
  }

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async {
    _shuffle = request.shuffleMode == ShuffleModeMessage.all;
    return SetShuffleModeResponse();
  }

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async {
    _setOrder(request.audioSourceMessage);
    return SetShuffleOrderResponse();
  }

  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(
    ConcatenatingMoveRequest request,
  ) async {
    final from = request.currentIndex;
    final to = request.newIndex;
    _files.insert(to, _files.removeAt(from));
    _order = [...request.shuffleOrder];
    if (_index == from) {
      _index = to;
    } else if (from < _index && to >= _index) {
      _index--;
    } else if (from > _index && to <= _index) {
      _index++;
    }
    _emit(_state);
    return ConcatenatingMoveResponse();
  }

  /// La app nunca quita la canción abierta: solo hay que recolocar el índice.
  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest request,
  ) async {
    _files.removeRange(request.startIndex, request.endIndex);
    _order = [...request.shuffleOrder];
    if (_index >= request.endIndex) {
      _index -= request.endIndex - request.startIndex;
    }
    _emit(_state);
    return ConcatenatingRemoveRangeResponse();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _errorTimer?.cancel();
    _abortOpening();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _mpv.dispose();
    await _events.close();
  }
}
