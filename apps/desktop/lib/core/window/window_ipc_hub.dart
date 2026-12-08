import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../audio/audio_port.dart';
import 'window_ipc_protocol.dart';
import 'window_roles.dart';

export '../system/desktop_system_bridge.dart' show DesktopMultiWindowTransport;
export 'window_ipc_protocol.dart';
export 'window_roles.dart';

typedef WindowAction = FutureOr<void> Function();

class PrimaryWindowIpcHost {
  PrimaryWindowIpcHost({
    required this.transport,
    required this.playback,
    this.onToggleLyricsLock,
    this.onFocusPrimary,
    this.onSetMiniPlayerMode,
    Duration Function()? elapsed,
    this.playbackGeneration,
    this.commandCacheCapacity = 256,
  }) : _elapsed = elapsed ?? _monotonicClock() {
    RangeError.checkValueInInterval(
      commandCacheCapacity,
      1,
      4096,
      'commandCacheCapacity',
    );
  }

  static const _clockInterval = Duration(milliseconds: 100);
  final WindowIpcTransport transport;
  final PlaybackCommands playback;
  final WindowAction? onToggleLyricsLock;
  final WindowAction? onFocusPrimary;
  final FutureOr<void> Function(String mode)? onSetMiniPlayerMode;
  final int Function()? playbackGeneration;
  final int commandCacheCapacity;
  final Duration Function() _elapsed;
  final String sessionId = _uniqueId();
  final _children = <String, WindowRole>{};
  final _completed = <(String, String), CommandAck>{};
  final _inFlight = <(String, String), Future<CommandAck>>{};
  late PlaybackSnapshot _latest;
  int _revision = 0;
  int _generation = 0;
  ProjectionLyricSnapshot? _lyrics;
  bool _locked = false;
  bool _closing = false;
  bool _disposed = false;
  Future<void>? _starting;
  Future<void>? _closingChildren;
  Duration? _lastFrameAt;
  WindowClock? _lastFrame;
  Timer? _clockTimer;

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    if (_disposed) throw StateError('Window host disposed');
    _latest = playback.snapshot.value;
    _revision = _latest.revision;
    _generation = playbackGeneration?.call() ?? 0;
    await transport.setHandler(_receive);
    if (_disposed) return;
    playback.snapshot.addListener(_onPlayback);
    _onPlayback();
  }

  ProjectionSnapshot _projection() => ProjectionSnapshot.fromPlayback(
    _latest.copyWith(revision: _revision),
    lyrics: _lyrics,
    lyricsLocked: _locked,
  );

  Future<void> publishLyrics(
    ProjectionLyricSnapshot? lyrics, {
    required bool locked,
  }) async {
    await start();
    if (_disposed || _closing) return;
    _lyrics = lyrics;
    _locked = locked;
    await _publishUpdate();
  }

  void _onPlayback() {
    final previous = _latest;
    _latest = playback.snapshot.value;
    final changedTrack =
        previous.currentTrack?.id != _latest.currentTrack?.id ||
        previous.currentIndex != _latest.currentIndex;
    final generation =
        playbackGeneration?.call() ?? (_generation + (changedTrack ? 1 : 0));
    final changedClock =
        generation != _generation ||
        previous.positionMs != _latest.positionMs ||
        previous.durationMs != _latest.durationMs ||
        previous.isPlaying != _latest.isPlaying;
    _generation = generation;
    if (previous.copyWith(
          revision: _latest.revision,
          positionMs: _latest.positionMs,
        ) !=
        _latest) {
      unawaited(_publishUpdate());
    }
    if (changedClock) {
      unawaited(
        publishClock(
          playbackGeneration: generation,
          positionMs: _latest.positionMs,
          durationMs: _latest.durationMs,
          playing: _latest.isPlaying,
        ),
      );
    }
  }

  Future<void> _publishUpdate() {
    _revision = max(_revision + 1, _latest.revision);
    return _broadcast(WindowIpcProtocol.update(sessionId, _projection()));
  }

  Future<void> publishClock({
    required int playbackGeneration,
    required int positionMs,
    required int durationMs,
    required bool playing,
    double rate = 1,
  }) async {
    if (_disposed || _closing || _children.isEmpty) return;
    final frame = (
      sessionId: sessionId,
      playbackGeneration: playbackGeneration,
      positionMs: positionMs,
      durationMs: durationMs,
      playing: playing,
      rate: rate,
    );
    final last = _lastFrame;
    if (last != null && playbackGeneration < last.playbackGeneration) return;
    final now = _elapsed();
    final sinceLastFrame = _lastFrameAt == null
        ? _clockInterval
        : now - _lastFrameAt!;
    _clockTimer?.cancel();
    if (last != null &&
        last.playbackGeneration == playbackGeneration &&
        last.playing == playing &&
        sinceLastFrame < _clockInterval) {
      _clockTimer = Timer(_clockInterval - sinceLastFrame, () {
        if (!_disposed && !_closing) unawaited(_emitClock(frame, _elapsed()));
      });
      return;
    }
    await _emitClock(frame, now);
  }

  Future<void> _emitClock(WindowClock frame, Duration now) {
    _lastFrame = frame;
    _lastFrameAt = now;
    return _broadcast(
      WindowIpcProtocol.clock(
        sessionId: sessionId,
        playbackGeneration: frame.playbackGeneration,
        positionMs: frame.positionMs,
        durationMs: frame.durationMs,
        playing: frame.playing,
        rate: frame.rate,
      ),
    );
  }

  Future<void> _broadcast(WindowIpcEnvelope message) => Future.wait(
    _children.keys.toList().map((id) async {
      try {
        await transport.send(id, message);
      } on WindowIpcTargetClosed {
        _children.remove(id);
      } catch (error) {
        _logFailure('sending ${message.type}', error);
      }
    }),
  );

  Future<Object?> _receive(WindowIpcEnvelope envelope) async {
    switch (envelope.type) {
      case 'hello':
        final hello = WindowIpcProtocol.parseHello(envelope);
        if (_closing || _disposed || hello.windowId == transport.windowId) {
          throw StateError('Cannot register this child window');
        }
        _children[hello.windowId] = hello.role;
        return WindowIpcProtocol.helloAck(sessionId, _projection());
      case 'command':
        final ack = await _handleCommand(
          WindowIpcProtocol.parseCommand(envelope),
        );
        return WindowIpcProtocol.commandAck(ack);
      default:
        throw const FormatException('Unexpected primary IPC message');
    }
  }

  Future<CommandAck> _handleCommand(WindowCommand request) async {
    if (request.sessionId != sessionId ||
        !_children.containsKey(request.windowId)) {
      return _reply(request, error: 'Invalid window session');
    }
    final key = (request.windowId, request.requestId);
    final cached = _completed.remove(key);
    if (cached != null) {
      _completed[key] = cached;
      return cached;
    }
    final inFlight = _inFlight[key];
    if (inFlight != null) return inFlight;
    if (_closing || _disposed || _inFlight.length >= commandCacheCapacity) {
      return _reply(request, error: 'Host is unavailable');
    }
    final pending = Future<CommandAck>.microtask(() => _dispatch(request));
    _inFlight[key] = pending;
    try {
      final ack = await pending;
      _completed[key] = ack;
      if (_completed.length > commandCacheCapacity) {
        _completed.remove(_completed.keys.first);
      }
      return ack;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<CommandAck> _dispatch(WindowCommand request) async {
    try {
      switch (request.op) {
        case 'toggleLyricsLock':
          final action = onToggleLyricsLock;
          if (action == null) {
            return _reply(request, error: 'Lyrics control is unavailable');
          }
          await action();
        case 'closeWindow':
          // Return the command ack before requesting teardown of the sending engine.
          Timer.run(() => unawaited(_closeChildFromCommand(request.windowId)));
        case 'focusPrimary':
          final action = onFocusPrimary;
          if (action == null) {
            return _reply(request, error: 'Primary focus is unavailable');
          }
          await action();
        case 'setMiniPlayerMode':
          final action = onSetMiniPlayerMode;
          final mode = request.args['mode'];
          if (_children[request.windowId] != WindowRole.miniPlayer ||
              action == null ||
              mode is! String ||
              mode.trim().isEmpty) {
            return _reply(request, error: 'Invalid MiniPlayer mode command');
          }
          await action(mode);
        default:
          final command = WindowIpcProtocol.playbackCommand(request);
          if (command == null) {
            return _reply(
              request,
              error: 'Unknown command or invalid arguments',
            );
          }
          final result = await playback.dispatch(command);
          return _reply(
            request,
            error: result.ok ? null : 'Playback command failed',
          );
      }
      return _reply(request);
    } catch (error) {
      _logFailure('running ${request.op}', error);
      return _reply(request, error: 'Window command failed');
    }
  }

  CommandAck _reply(WindowCommand request, {String? error}) => CommandAck(
    requestId: request.requestId,
    revision: _revision,
    ok: error == null,
    error: error,
  );

  Future<void> _closeChildFromCommand(String id) async {
    try {
      await _closeChild(id);
    } catch (error) {
      _logFailure('closing child window', error);
    }
  }

  Future<void> _closeChild(String id) async {
    await transport.closeWindow(id);
    _children.remove(id);
  }

  Future<void> closeAllChildren() => _closingChildren ??= _closeAllChildren();

  Future<void> _closeAllChildren() async {
    _closing = true;
    _clockTimer?.cancel();
    await Future.wait(_inFlight.values.toList());
    await Future.wait(_children.keys.toList().map(_closeChild));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _clockTimer?.cancel();
    playback.snapshot.removeListener(_onPlayback);
    await _starting;
    if (_starting != null) await transport.setHandler(null);
  }
}

class SecondaryWindowIpcClient {
  SecondaryWindowIpcClient({
    required this.transport,
    required this.primaryWindowId,
    required this.role,
  });

  final WindowIpcTransport transport;
  final String primaryWindowId;
  final WindowRole role;
  final ValueNotifier<ProjectionSnapshot> _snapshot = ValueNotifier(
    ProjectionSnapshot.fromPlayback(PlaybackSnapshot.empty),
  );
  ValueListenable<ProjectionSnapshot> get snapshot => _snapshot;
  final String _requestPrefix = _uniqueId();
  int _requestNumber = 0;
  String? _sessionId;
  int _generation = -1;
  WindowUpdate? _pendingUpdate;
  WindowClock? _pendingClock;
  WindowClock? get clock => _clock;
  WindowClock? _clock;
  Future<void>? _connecting;
  bool _handlerInstalled = false;
  bool _disposed = false;

  Future<void> connect() {
    if (_disposed) throw StateError('Window client disposed');
    return _connecting ??= _connect().whenComplete(() => _connecting = null);
  }

  Future<void> _connect() async {
    if (!_handlerInstalled) {
      await transport.setHandler(_receive);
      _handlerInstalled = true;
    }
    if (_disposed) return;
    final raw = await transport.send(
      primaryWindowId,
      WindowIpcProtocol.hello(
        windowId: transport.windowId,
        role: role,
        lastRevision: _sessionId == null ? -1 : _snapshot.value.revision,
      ),
    );
    if (_disposed) return;
    final ack = WindowIpcProtocol.parseHelloAck(raw);
    if (_sessionId != ack.sessionId) {
      _sessionId = ack.sessionId;
      _generation = -1;
      _clock = null;
      _snapshot.value = ack.snapshot;
    } else {
      _applyUpdate(ack);
    }
    final update = _pendingUpdate;
    final clock = _pendingClock;
    _pendingUpdate = null;
    _pendingClock = null;
    if (update != null) _applyUpdate(update);
    if (clock != null) _applyClock(clock);
  }

  Object? _receive(WindowIpcEnvelope envelope) {
    if (_disposed) return WindowIpcProtocol.ack;
    switch (envelope.type) {
      case 'update':
        final update = WindowIpcProtocol.parseUpdate(envelope);
        if (_connecting != null && _sessionId != update.sessionId) {
          final pending = _pendingUpdate;
          if (pending?.sessionId != update.sessionId ||
              pending!.snapshot.revision < update.snapshot.revision) {
            _pendingUpdate = update;
            _pendingClock = null;
          }
        }
        _applyUpdate(update);
      case 'clock':
        final frame = WindowIpcProtocol.parseClock(envelope);
        if (_connecting != null && _sessionId != frame.sessionId) {
          _pendingClock = frame;
        }
        _applyClock(frame);
      default:
        throw const FormatException('Unexpected secondary IPC message');
    }
    return WindowIpcProtocol.ack;
  }

  void _applyUpdate(WindowUpdate update) {
    if (update.sessionId != _sessionId ||
        update.snapshot.revision <= _snapshot.value.revision) {
      return;
    }
    _clock = null;
    _snapshot.value = update.snapshot;
  }

  void _applyClock(WindowClock frame) {
    if (frame.sessionId != _sessionId ||
        frame.playbackGeneration < _generation) {
      return;
    }
    _generation = frame.playbackGeneration;
    _clock = frame;
    _snapshot.value = _snapshot.value.withClock(frame);
  }

  Future<CommandAck> sendCommand(
    String op, [
    Map<String, Object?> args = const {},
  ]) async {
    final session = _sessionId;
    if (_disposed || session == null) {
      throw StateError('Window client is disconnected');
    }
    final id = '$_requestPrefix-${++_requestNumber}';
    final ack = WindowIpcProtocol.parseCommandAck(
      await transport.send(
        primaryWindowId,
        WindowIpcProtocol.command(
          sessionId: session,
          windowId: transport.windowId,
          requestId: id,
          op: op,
          args: args,
        ),
      ),
    );
    if (ack.requestId != id) {
      throw const FormatException('Mismatched IPC request ID');
    }
    return ack;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _snapshot.dispose();
    try {
      await _connecting;
    } finally {
      if (_handlerInstalled) await transport.setHandler(null);
    }
  }
}

Duration Function() _monotonicClock() {
  final stopwatch = Stopwatch()..start();
  return () => stopwatch.elapsed;
}

String _uniqueId() {
  final random = Random.secure();
  return base64UrlEncode(List.generate(16, (_) => random.nextInt(256)));
}

void _logFailure(String operation, Object error) =>
    debugPrint('Window IPC error $operation: ${error.runtimeType}');
