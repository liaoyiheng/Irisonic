import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:irisonic_desktop/core/async/cancel_token.dart';
import 'package:irisonic_desktop/core/audio/audio_clock.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/audio/media_kit_backend.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';

MusicInfo makeTestTrack(
  String id, {
  String name = 'Track',
  String singer = 'Artist',
  String source = MusicSources.wy,
  String? interval = '03:00',
  String albumName = 'Album',
  String? albumId,
  String? filePath,
  List<QualityItem> qualitys = const <QualityItem>[
    QualityItem(type: '128k', size: '3M'),
    QualityItem(type: '320k', size: '8M'),
    QualityItem(type: 'flac', size: '28M'),
  ],
  Map<String, Map<String, String?>> qualityMap =
      const <String, Map<String, String?>>{},
}) => MusicInfo(
  id: id,
  name: name,
  singer: singer,
  source: source,
  interval: interval,
  meta: MusicMeta(
    songId: id,
    albumName: albumName,
    albumId: albumId,
    filePath: filePath,
    qualitys: qualitys,
    qualityMap: qualityMap,
  ),
);

/// Deterministic clock with manually controllable virtual time and delays.
class FakeAudioClock implements AudioClock {
  FakeAudioClock([DateTime? initialTime])
    : _currentTime = initialTime ?? DateTime.utc(2026, 1, 1, 12, 0, 0);

  DateTime _currentTime;
  final List<_PendingDelay> _delays = <_PendingDelay>[];
  final List<_FakeTimerHandle> _timers = <_FakeTimerHandle>[];

  @override
  DateTime now() => _currentTime;

  @override
  Future<void> delay(Duration duration) {
    if (duration <= Duration.zero) return Future<void>.value();
    final completer = Completer<void>();
    _delays.add(_PendingDelay(_currentTime.add(duration), completer));
    return completer.future;
  }

  @override
  TimerHandle startPeriodic(Duration interval, void Function() onTick) {
    final handle = _FakeTimerHandle(
      nextFireAt: _currentTime.add(interval),
      interval: interval,
      onTick: onTick,
    );
    _timers.add(handle);
    return handle;
  }

  /// Advances virtual time by [step], firing due delays and periodic timers.
  Future<void> advance(Duration step) async {
    await Future<void>.delayed(Duration.zero);
    final target = _currentTime.add(step);
    while (true) {
      final nextDelay = _nextDueDelay(target);
      final nextTimer = _nextDueTimer(target);
      DateTime? nextAt;
      if (nextDelay != null) nextAt = nextDelay.fireAt;
      if (nextTimer != null &&
          (nextAt == null || nextTimer.nextFireAt.isBefore(nextAt))) {
        nextAt = nextTimer.nextFireAt;
      }
      if (nextAt == null) break;
      _currentTime = nextAt;
      _fireDueDelays();
      _fireDueTimers();
      await Future<void>.delayed(Duration.zero);
    }
    _currentTime = target;
    await Future<void>.delayed(Duration.zero);
  }

  _PendingDelay? _nextDueDelay(DateTime limit) {
    _PendingDelay? best;
    for (final item in _delays) {
      if (item.completer.isCompleted || item.fireAt.isAfter(limit)) continue;
      if (best == null || item.fireAt.isBefore(best.fireAt)) best = item;
    }
    return best;
  }

  _FakeTimerHandle? _nextDueTimer(DateTime limit) {
    _FakeTimerHandle? best;
    for (final timer in _timers) {
      if (!timer.isActive || timer.nextFireAt.isAfter(limit)) continue;
      if (best == null || timer.nextFireAt.isBefore(best.nextFireAt)) {
        best = timer;
      }
    }
    return best;
  }

  void _fireDueDelays() {
    for (final item in List<_PendingDelay>.of(_delays)) {
      if (!item.completer.isCompleted && !item.fireAt.isAfter(_currentTime)) {
        _delays.remove(item);
        item.completer.complete();
      }
    }
  }

  void _fireDueTimers() {
    for (final timer in List<_FakeTimerHandle>.of(_timers)) {
      if (!timer.isActive) {
        _timers.remove(timer);
        continue;
      }
      if (!timer.nextFireAt.isAfter(_currentTime)) {
        timer.nextFireAt = _currentTime.add(timer.interval);
        timer.onTick();
      }
    }
  }

  @override
  Future<T?> runWithTimeout<T>(
    Future<T> Function() action,
    Duration timeout, {
    CancelToken? cancel,
  }) => AudioClock(now: now, delay: delay, periodic: startPeriodic)
      .runWithTimeout<T>(action, timeout, cancel: cancel);
}

class _PendingDelay {
  _PendingDelay(this.fireAt, this.completer);
  final DateTime fireAt;
  final Completer<void> completer;
}

class _FakeTimerHandle implements TimerHandle {
  _FakeTimerHandle({
    required this.nextFireAt,
    required this.interval,
    required this.onTick,
  });

  DateTime nextFireAt;
  final Duration interval;
  final void Function() onTick;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  void cancel() {
    _active = false;
  }
}

/// Fake [AudioPort] + [DspAudioTarget] + [OutputEventsAudioPort] for controller
/// and crossfade unit tests.
class FakeAudioPort
    implements AudioPort, DspAudioTarget, OutputEventsAudioPort {
  FakeAudioPort({this.name = 'slot', List<OutputDevice>? initialOutputs})
    : _outputs =
          initialOutputs ??
          const <OutputDevice>[
            OutputDevice(id: 'auto', description: 'Auto', isDefault: true),
            OutputDevice(id: 'wasapi/spk', description: 'Speakers'),
          ];

  final String name;
  final StreamController<AudioEvent> _events =
      StreamController<AudioEvent>.broadcast();
  final StreamController<List<OutputDevice>> _devices =
      StreamController<List<OutputDevice>>.broadcast();

  List<OutputDevice> _outputs;
  final List<ResolvedAudio> openedSources = <ResolvedAudio>[];
  final List<int> volumeHistory = <int>[];
  final List<String?> appliedGraphs = <String?>[];
  final List<int> seekPositions = <int>[];
  final List<String> switchedOutputs = <String>[];

  bool openShouldThrow = false;
  bool filterGraphShouldFail = false;
  bool isPlaying = false;
  int currentVolume = 80;
  String _currentDeviceId = 'auto';
  String _ao = 'wasapi';
  int playCount = 0;
  int pauseCount = 0;
  bool disposed = false;

  @override
  Stream<AudioEvent> get events => _events.stream;

  @override
  Stream<List<OutputDevice>> get outputDevicesStream => _devices.stream;

  @override
  String get currentDeviceId => _currentDeviceId;

  @override
  Future<String> currentAo() async => _ao;

  set aoName(String value) => _ao = value;

  void emitEvent(AudioEvent event) {
    if (!disposed) _events.add(event);
  }

  void setOutputsAndNotify(List<OutputDevice> devices) {
    _outputs = List<OutputDevice>.of(devices);
    if (!disposed) _devices.add(_outputs);
  }

  @override
  Future<void> open(ResolvedAudio source, {int initialPositionMs = 0}) async {
    if (openShouldThrow) throw StateError('Fake open failure on $name');
    openedSources.add(source);
    isPlaying = false;
  }

  @override
  Future<void> play() async {
    playCount++;
    isPlaying = true;
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    isPlaying = false;
  }

  @override
  Future<void> seek(int positionMs) async {
    seekPositions.add(positionMs);
  }

  @override
  Future<void> setVolume(int volumePercent) async {
    currentVolume = volumePercent;
    volumeHistory.add(volumePercent);
  }

  @override
  Future<List<OutputDevice>> listOutputs() async => _outputs;

  @override
  Future<void> switchOutput(String deviceId) async {
    _currentDeviceId = deviceId;
    switchedOutputs.add(deviceId);
  }

  @override
  Future<bool> applyFilterGraph(String? graph) async {
    if (filterGraphShouldFail) return false;
    appliedGraphs.add(graph);
    return true;
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await _events.close();
    await _devices.close();
  }
}

/// Fake [MediaKitBackend] for testing [MediaKitAudioPort] in pure unit tests.
class FakeMediaKitBackend implements MediaKitBackend {
  final Map<String, String> properties = <String, String>{};
  final List<List<String>> commands = <List<String>>[];
  final List<({String uri, Map<String, String>? headers, Duration? start, bool play})>
  openedCalls =
      <({String uri, Map<String, String>? headers, Duration? start, bool play})>[];

  final StreamController<Duration> positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> durationCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<bool> completedCtrl =
      StreamController<bool>.broadcast();
  final StreamController<BackendAudioFormat> audioParamsCtrl =
      StreamController<BackendAudioFormat>.broadcast();
  final StreamController<List<OutputDevice>> audioDevicesCtrl =
      StreamController<List<OutputDevice>>.broadcast();
  final StreamController<String> errorCtrl =
      StreamController<String>.broadcast();
  final StreamController<BackendLogEntry> logCtrl =
      StreamController<BackendLogEntry>.broadcast();

  bool rejectNextAfSet = false;
  String audioDeviceListJson =
      '[{"name":"auto","description":"Autoselect"},{"name":"wasapi/{1}","description":"Headphones"}]';
  String currentAoValue = 'wasapi';
  double? lastVolume;
  String? lastAudioDevice;
  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  bool disposed = false;

  @override
  Future<void> ensureInitialized() async {}

  @override
  Future<void> setProperty(String name, String value) async {
    properties[name] = value;
  }

  @override
  Future<String> getProperty(String name) async {
    if (name == 'audio-device-list') return audioDeviceListJson;
    if (name == 'current-ao') return currentAoValue;
    return properties[name] ?? '';
  }

  @override
  Future<void> command(List<String> args) async {
    commands.add(List<String>.of(args));
    if (args.length >= 2 && args[0] == 'af' && args[1] == 'set') {
      if (rejectNextAfSet) {
        rejectNextAfSet = false;
        logCtrl.add((level: 'error', prefix: 'lavfi', text: 'Invalid filter'));
        return;
      }
      properties['af'] = args.length >= 3 ? args[2] : '';
    } else if (args.length >= 2 && args[0] == 'af' && args[1] == 'clr') {
      properties['af'] = '';
    }
  }

  @override
  Future<void> open(
    String uri, {
    Map<String, String>? headers,
    Duration? start,
    bool play = false,
  }) async {
    openedCalls.add((uri: uri, headers: headers, start: start, play: play));
  }

  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> setAudioDevice(String deviceId) async {
    lastAudioDevice = deviceId;
    properties['audio-device'] = deviceId;
  }

  @override
  Stream<Duration> get positionStream => positionCtrl.stream;
  @override
  Stream<Duration> get durationStream => durationCtrl.stream;
  @override
  Stream<bool> get completedStream => completedCtrl.stream;
  @override
  Stream<BackendAudioFormat> get audioParamsStream => audioParamsCtrl.stream;
  @override
  Stream<List<OutputDevice>> get audioDevicesStream => audioDevicesCtrl.stream;
  @override
  Stream<String> get errorStream => errorCtrl.stream;
  @override
  Stream<BackendLogEntry> get logStream => logCtrl.stream;

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await positionCtrl.close();
    await durationCtrl.close();
    await completedCtrl.close();
    await audioParamsCtrl.close();
    await audioDevicesCtrl.close();
    await errorCtrl.close();
    await logCtrl.close();
  }
}

/// Fake [UserSourcePort] with scripted responses and call recording.
class FakeUserSourcePort implements UserSourcePort {
  FakeUserSourcePort({UserSourceStatus? initialStatus})
    : _status = ValueNotifier<UserSourceStatus>(
        initialStatus ??
            const UserSourceStatus(
              activeScriptId: 'script_1',
              activeScriptName: 'TestScript',
              initialized: true,
              supportedSources: <String, List<String>>{
                MusicSources.wy: <String>['flac', '320k', '128k'],
                MusicSources.tx: <String>['flac', '320k', '128k'],
                MusicSources.kw: <String>['320k', '128k'],
                MusicSources.kg: <String>['128k'],
                MusicSources.mg: <String>['128k'],
              },
            ),
      );

  final ValueNotifier<UserSourceStatus> _status;
  final List<(String trackId, String source, String quality)> requestedUrls =
      <(String, String, String)>[];

  Future<String?> Function(MusicInfo track, String quality)? onGetMusicUrl;
  Future<UserSourceStatus> Function(Duration? timeout)? onAwaitInit;

  @override
  ValueListenable<UserSourceStatus> get status => _status;

  set currentStatus(UserSourceStatus value) => _status.value = value;

  @override
  Future<void> activate(UserScript script) async {}

  @override
  Future<void> unload() async {
    _status.value = UserSourceStatus.idle;
  }

  @override
  Future<UserSourceStatus> awaitInitialized({Duration? timeout}) async {
    if (onAwaitInit != null) return onAwaitInit!(timeout);
    return _status.value;
  }

  @override
  bool supportsAction(String source, String action) =>
      _status.value.initialized &&
      action == 'musicUrl' &&
      _status.value.supportedSources.containsKey(source);

  @override
  Future<String?> getMusicUrl(MusicInfo track, String quality) async {
    requestedUrls.add((track.id, track.source, quality));
    if (onGetMusicUrl != null) return onGetMusicUrl!(track, quality);
    return 'https://cdn.example.com/${track.id}/$quality.mp3';
  }

  @override
  Future<LyricData?> getLyricOverride(MusicInfo track) async => null;

  @override
  Future<String?> getPicOverride(MusicInfo track) async => null;

  @override
  Future<void> dispose() async {
    _status.dispose();
  }
}

/// Fake [CatalogPort] for testing cross-source fallback `searchMusic`.
class FakeCatalogPort implements CatalogPort {
  final List<(String action, JsonObject params)> calls =
      <(String, JsonObject)>[];
  Future<JsonObject> Function(String action, JsonObject params)? onDispatch;

  @override
  Future<JsonObject> dispatch(
    String action, [
    JsonObject params = const <String, Object?>{},
  ]) async {
    calls.add((action, params));
    if (onDispatch != null) return onDispatch!(action, params);
    return const <String, Object?>{'list': <Object?>[]};
  }

  @override
  Future<void> dispose() async {}
}
