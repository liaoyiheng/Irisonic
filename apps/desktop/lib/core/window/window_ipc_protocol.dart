import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../audio/audio_port.dart';
import '../model/catalog_models.dart';
import '../model/music_info.dart';
import 'window_roles.dart';

part 'window_ipc_projection.dart';

const _version = 1;

abstract final class RectClampHelper {
  static Rect clamp(Rect bounds, Rect workArea) {
    if (!workArea.isFinite || workArea.isEmpty) {
      throw ArgumentError.value(workArea, 'workArea');
    }
    if (!bounds.isFinite || bounds.isEmpty) return workArea;
    final width = min(bounds.width, workArea.width);
    final height = min(bounds.height, workArea.height);
    return Rect.fromLTWH(
      bounds.left.clamp(workArea.left, workArea.right - width),
      bounds.top.clamp(workArea.top, workArea.bottom - height),
      width,
      height,
    );
  }
}

typedef WindowIpcHandler = FutureOr<Object?> Function(WindowIpcEnvelope);

abstract interface class WindowIpcTransport {
  String get windowId;
  Future<void> setHandler(WindowIpcHandler? handler);
  Future<Object?> send(String targetWindowId, WindowIpcEnvelope message);
  Future<void> closeWindow(String targetWindowId);
}

final class WindowIpcTargetClosed implements Exception {
  const WindowIpcTargetClosed(this.windowId);

  final String windowId;
}

typedef WindowHello = ({String windowId, WindowRole role, int lastRevision});
typedef WindowUpdate = ({String sessionId, ProjectionSnapshot snapshot});
typedef WindowClock = ({
  String sessionId,
  int playbackGeneration,
  int positionMs,
  int durationMs,
  bool playing,
  double rate,
});
typedef WindowCommand = ({
  String sessionId,
  String windowId,
  String requestId,
  String op,
  Map<String, Object?> args,
});

/// Maps v1 envelopes and replies to checked application data.
abstract final class WindowIpcProtocol {
  static const ack = <String, Object?>{'ok': true};

  static WindowIpcEnvelope decode(Object? value) {
    final wire = _readMap(value);
    _checkVersion(wire['v']);
    return WindowIpcEnvelope(
      type: wire._string('type'),
      payload: _readMap(wire['payload']),
    );
  }

  static WindowIpcEnvelope hello({
    required String windowId,
    required WindowRole role,
    required int lastRevision,
  }) => WindowIpcEnvelope(
    type: 'hello',
    payload: {
      'windowId': windowId,
      'role': role.name,
      'lastRevision': lastRevision,
    },
  );

  static WindowHello parseHello(WindowIpcEnvelope envelope) {
    final value = _payload(envelope, 'hello');
    final roleName = value._string('role');
    final role = WindowRole.values
        .where((role) => role.name == roleName)
        .firstOrNull;
    if (role == null || role == WindowRole.primary) {
      throw const FormatException('Expected a secondary window role');
    }
    return (
      windowId: value._string('windowId'),
      role: role,
      lastRevision: value._integer('lastRevision', min: -1),
    );
  }

  static Map<String, Object?> helloAck(
    String sessionId,
    ProjectionSnapshot snapshot,
  ) => {'v': _version, ...update(sessionId, snapshot).payload};

  static WindowUpdate parseHelloAck(Object? raw) {
    final value = _readMap(raw);
    _checkVersion(value['v']);
    return _readUpdate(value);
  }

  static WindowIpcEnvelope update(
    String sessionId,
    ProjectionSnapshot snapshot,
  ) => WindowIpcEnvelope(
    type: 'update',
    payload: {
      'sessionId': sessionId,
      'revision': snapshot.revision,
      'snapshot': snapshot.toMap(),
    },
  );

  static WindowUpdate parseUpdate(WindowIpcEnvelope envelope) =>
      _readUpdate(_payload(envelope, 'update'));

  static WindowUpdate _readUpdate(Map<String, Object?> value) {
    final snapshot = ProjectionSnapshot.fromMap(_readMap(value['snapshot']));
    if (snapshot.revision != value._integer('revision', min: 0)) {
      throw const FormatException('IPC snapshot revision mismatch');
    }
    return (sessionId: value._string('sessionId'), snapshot: snapshot);
  }

  static WindowIpcEnvelope clock({
    required String sessionId,
    required int playbackGeneration,
    required int positionMs,
    required int durationMs,
    required bool playing,
    required double rate,
  }) => WindowIpcEnvelope(
    type: 'clock',
    payload: {
      'sessionId': sessionId,
      'playbackGeneration': playbackGeneration,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'playing': playing,
      'rate': rate,
    },
  );

  static WindowClock parseClock(WindowIpcEnvelope envelope) {
    final value = _payload(envelope, 'clock');
    final rate = value._field<num>('rate').toDouble();
    if (!rate.isFinite || rate <= 0) {
      throw const FormatException('Invalid IPC playback rate');
    }
    return (
      sessionId: value._string('sessionId'),
      playbackGeneration: value._integer('playbackGeneration', min: 0),
      positionMs: value._integer('positionMs', min: 0),
      durationMs: value._integer('durationMs', min: 0),
      playing: value._field<bool>('playing'),
      rate: rate,
    );
  }

  static WindowIpcEnvelope command({
    required String sessionId,
    required String windowId,
    required String requestId,
    required String op,
    Map<String, Object?> args = const {},
  }) => WindowIpcEnvelope(
    type: 'command',
    payload: {
      'sessionId': sessionId,
      'windowId': windowId,
      'requestId': requestId,
      'op': op,
      'args': args,
    },
  );

  static WindowCommand parseCommand(WindowIpcEnvelope envelope) {
    final value = _payload(envelope, 'command');
    return (
      sessionId: value._string('sessionId'),
      windowId: value._string('windowId'),
      requestId: value._string('requestId'),
      op: value._string('op'),
      args: _readMap(value['args']),
    );
  }

  static PlaybackCommand? playbackCommand(WindowCommand request) {
    final id = request.requestId;
    final index = request.args['index'];
    final position = request.args['positionMs'];
    final volume = request.args['volumePercent'];
    return switch (request.op) {
      'play' when index == null || (index is int && index >= 0) => PlayCommand(
        requestId: id,
        index: index as int?,
      ),
      'pause' => PauseCommand(requestId: id),
      'togglePlayPause' => TogglePlayPauseCommand(requestId: id),
      'next' => NextTrackCommand(requestId: id),
      'previous' => PreviousTrackCommand(requestId: id),
      'seek' when position is int && position >= 0 => SeekCommand(
        requestId: id,
        positionMs: position,
      ),
      'setVolume' when volume is int && volume >= 0 && volume <= 100 =>
        SetVolumeCommand(requestId: id, volumePercent: volume),
      'cyclePlayMode' => CyclePlayModeCommand(requestId: id),
      'toggleFavorite' => ToggleFavoriteCommand(requestId: id),
      _ => null,
    };
  }

  static Map<String, Object?> commandAck(CommandAck ack) => {
    'requestId': ack.requestId,
    'ok': ack.ok,
    'revision': ack.revision,
    if (ack.error != null) 'error': ack.error,
  };

  static CommandAck parseCommandAck(Object? raw) {
    final value = _readMap(raw);
    return CommandAck(
      requestId: value._string('requestId'),
      ok: value._field<bool>('ok'),
      revision: value._integer('revision', min: 0),
      error: value._optional<String>('error'),
    );
  }

  static Map<String, Object?> _payload(
    WindowIpcEnvelope envelope,
    String type,
  ) {
    _checkVersion(envelope.v);
    if (envelope.type != type) throw FormatException('Expected IPC $type');
    return envelope.payload;
  }

  static void _checkVersion(Object? version) {
    if (version is! int || version != _version) {
      throw const FormatException('Unsupported window IPC version');
    }
  }
}

Map<String, Object?> _readMap(Object? value) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw const FormatException('Expected a string-keyed IPC map');
  }
  return Map<String, Object?>.unmodifiable(value);
}

extension _IpcFields on Map<String, Object?> {
  T _field<T>(String key) {
    final value = this[key];
    if (value is T) return value;
    throw FormatException('Invalid IPC field $key');
  }

  T? _optional<T>(String key) => this[key] == null ? null : _field<T>(key);

  String _string(String key) {
    final value = _field<String>(key);
    if (value.trim().isEmpty) throw FormatException('Empty IPC field $key');
    return value;
  }

  int _integer(String key, {required int min, int? max}) {
    final value = _field<int>(key);
    if (value < min || (max != null && value > max)) {
      throw FormatException('Out of range IPC field $key');
    }
    return value;
  }
}
