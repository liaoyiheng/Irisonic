import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'audio_port.dart';

/// Filter-graph capability implemented by [AudioPort] backends that support
/// live FFmpeg/libmpv `af` filter chains.
abstract interface class DspAudioTarget {
  Future<bool> applyFilterGraph(String? graph);
}

/// Device-hotplug and backend inspection extensions for [AudioPort].
abstract interface class OutputEventsAudioPort implements AudioPort {
  Stream<List<OutputDevice>> get outputDevicesStream;
  String get currentDeviceId;
  Future<String> currentAo();
}

/// Log record emitted by the underlying libmpv backend.
typedef BackendLogEntry = ({String level, String prefix, String text});

/// Audio stream parameters emitted by the underlying libmpv backend.
typedef BackendAudioFormat = ({int? sampleRate, int? channelCount});

/// Internal adapter isolating `package:media_kit` for deterministic unit tests.
abstract interface class MediaKitBackend {
  Future<void> ensureInitialized();
  Future<void> setProperty(String name, String value);
  Future<String> getProperty(String name);
  Future<void> command(List<String> args);
  Future<void> open(
    String uri, {
    Map<String, String>? headers,
    Duration? start,
    bool play = false,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> setVolume(double volume);
  Future<void> setAudioDevice(String deviceId);

  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<BackendAudioFormat> get audioParamsStream;
  Stream<List<OutputDevice>> get audioDevicesStream;
  Stream<String> get errorStream;
  Stream<BackendLogEntry> get logStream;

  Future<void> dispose();
}

/// Real `package:media_kit` + `libmpv` backend for desktop playback.
class RealMediaKitBackend implements MediaKitBackend {
  RealMediaKitBackend({this._logLevel = MPVLogLevel.warn});

  final MPVLogLevel _logLevel;
  Player? _player;
  NativePlayer? _native;

  Player _requirePlayer() {
    final player = _player;
    if (player == null) {
      throw StateError('MediaKitBackend has not been initialized');
    }
    return player;
  }

  NativePlayer _requireNative() {
    final native = _native;
    if (native == null) {
      throw StateError('MediaKitBackend native player is unavailable');
    }
    return native;
  }

  @override
  Future<void> ensureInitialized() async {
    if (_player != null) return;
    MediaKit.ensureInitialized();
    final player = Player(configuration: PlayerConfiguration(logLevel: _logLevel));
    final platform = player.platform;
    if (platform is! NativePlayer) {
      await player.dispose();
      throw StateError('Expected NativePlayer on Windows desktop');
    }
    _player = player;
    _native = platform;
    await platform.waitForPlayerInitialization;
  }

  @override
  Future<void> setProperty(String name, String value) =>
      _requireNative().setProperty(name, value);

  @override
  Future<String> getProperty(String name) => _requireNative().getProperty(name);

  @override
  Future<void> command(List<String> args) => _requireNative().command(args);

  @override
  Future<void> open(
    String uri, {
    Map<String, String>? headers,
    Duration? start,
    bool play = false,
  }) => _requirePlayer().open(
    Media(
      uri,
      httpHeaders: (headers == null || headers.isEmpty) ? null : headers,
      start: start,
    ),
    play: play,
  );

  @override
  Future<void> play() => _requirePlayer().play();

  @override
  Future<void> pause() => _requirePlayer().pause();

  @override
  Future<void> stop() => _requirePlayer().stop();

  @override
  Future<void> setVolume(double volume) => _requirePlayer().setVolume(volume);

  @override
  Future<void> setAudioDevice(String deviceId) =>
      _requirePlayer().setAudioDevice(AudioDevice(deviceId, ''));

  @override
  Stream<Duration> get positionStream => _requirePlayer().stream.position;

  @override
  Stream<Duration> get durationStream => _requirePlayer().stream.duration;

  @override
  Stream<bool> get completedStream => _requirePlayer().stream.completed;

  @override
  Stream<BackendAudioFormat> get audioParamsStream => _requirePlayer()
      .stream
      .audioParams
      .map((p) => (sampleRate: p.sampleRate, channelCount: p.channelCount));

  @override
  Stream<List<OutputDevice>> get audioDevicesStream => _requirePlayer()
      .stream
      .audioDevices
      .map(
        (list) => list
            .map(
              (d) => OutputDevice(
                id: d.name,
                description: d.description,
                isDefault: d.name == 'auto',
              ),
            )
            .toList(growable: false),
      );

  @override
  Stream<String> get errorStream => _requirePlayer().stream.error;

  @override
  Stream<BackendLogEntry> get logStream => _requirePlayer().stream.log.map(
    (entry) => (level: entry.level, prefix: entry.prefix, text: entry.text),
  );

  @override
  Future<void> dispose() async {
    final player = _player;
    _player = null;
    _native = null;
    if (player != null) {
      await player.dispose();
    }
  }
}
