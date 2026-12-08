import 'dart:async';
import 'dart:convert';

import 'audio_clock.dart';
import 'audio_port.dart';
import 'media_kit_backend.dart';

/// [AudioPort] implementation backed by a single libmpv / media_kit player
/// instance with WASAPI routing, exact seeking, and rollback-safe `lavfi` DSP.
class MediaKitAudioPort
    implements AudioPort, DspAudioTarget, OutputEventsAudioPort {
  MediaKitAudioPort({
    MediaKitBackend? backend,
    this._clock = const AudioClock(),
    this._filterVerifyDelay = const Duration(milliseconds: 60),
  }) : _backend = backend ?? RealMediaKitBackend();

  static const String autoDeviceId = 'auto';

  static const Map<String, String> initProperties = <String, String>{
    'vid': 'no',
    'audio-exclusive': 'no',
    'audio-fallback-to-null': 'no',
    'gapless-audio': 'weak',
    'audio-device': autoDeviceId,
    'cache': 'auto',
    'demuxer-max-bytes': '67108864',
    'demuxer-max-back-bytes': '16777216',
    'cache-on-disk': 'no',
  };

  static final RegExp _urlQueryPattern = RegExp(
    r'(https?://[^\s?#]+)\?[^\s]*',
    caseSensitive: false,
  );
  static final RegExp _urlCredsPattern = RegExp(
    r'(https?://)[^/@\s]+@',
    caseSensitive: false,
  );

  final MediaKitBackend _backend;
  final AudioClock _clock;
  final Duration _filterVerifyDelay;

  final StreamController<AudioEvent> _events =
      StreamController<AudioEvent>.broadcast();
  final StreamController<List<OutputDevice>> _devices =
      StreamController<List<OutputDevice>>.broadcast();
  final List<StreamSubscription<Object?>> _subs =
      <StreamSubscription<Object?>>[];

  Future<void>? _initFuture;
  bool _disposed = false;
  bool _hasActiveMedia = false;
  bool _readyEmitted = false;
  bool _completedEmitted = false;
  int _lastDurationMs = 0;
  int _lastPositionMs = -1;
  int _lastSampleRateHz = 0;
  int _lastChannels = 0;
  int _filterErrorSeq = 0;
  String? _lastValidFilterGraph;
  String _currentDeviceId = autoDeviceId;
  String? _lastErrorEmitted;

  @override
  Stream<AudioEvent> get events => _events.stream;

  @override
  Stream<List<OutputDevice>> get outputDevicesStream => _devices.stream;

  @override
  String get currentDeviceId => _currentDeviceId;

  Future<void> ensureInitialized() {
    if (_disposed) {
      return Future<void>.error(
        StateError('MediaKitAudioPort has been disposed'),
      );
    }
    return _initFuture ??= _initializeInternal().catchError((
      Object error,
      StackTrace stack,
    ) {
      _initFuture = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _initializeInternal() async {
    await _backend.ensureInitialized();
    for (final entry in initProperties.entries) {
      await _backend.setProperty(entry.key, entry.value);
    }
    _attachStreams();
  }

  void _attachStreams() {
    _subs.add(_backend.durationStream.listen(_onDuration));
    _subs.add(_backend.positionStream.listen(_onPosition));
    _subs.add(_backend.completedStream.listen(_onCompleted));
    _subs.add(_backend.audioParamsStream.listen(_onAudioParams));
    _subs.add(_backend.audioDevicesStream.listen(_onAudioDevices));
    _subs.add(_backend.errorStream.listen(_onError));
    _subs.add(_backend.logStream.listen(_onLog));
  }

  @override
  Future<void> open(ResolvedAudio source, {int initialPositionMs = 0}) async {
    await ensureInitialized();
    if (_disposed) return;
    _resetPerOpenState();
    final start = initialPositionMs > 0
        ? Duration(milliseconds: initialPositionMs)
        : null;
    await _backend.open(
      source.uri,
      headers: source.headers.isEmpty ? null : source.headers,
      start: start,
      play: false,
    );
  }

  void _resetPerOpenState() {
    _hasActiveMedia = true;
    _readyEmitted = false;
    _completedEmitted = false;
    _lastDurationMs = 0;
    _lastPositionMs = -1;
    _lastSampleRateHz = 0;
    _lastChannels = 0;
    _lastErrorEmitted = null;
  }

  @override
  Future<void> play() async {
    await ensureInitialized();
    if (_disposed) return;
    _completedEmitted = false;
    await _backend.play();
  }

  @override
  Future<void> pause() async {
    await ensureInitialized();
    if (_disposed) return;
    await _backend.pause();
  }

  /// Stops current media without closing the port.
  Future<void> stop() async {
    if (_initFuture == null || _disposed) return;
    await ensureInitialized();
    _hasActiveMedia = false;
    _readyEmitted = false;
    _completedEmitted = false;
    await _backend.stop();
  }

  @override
  Future<void> seek(int positionMs) async {
    await ensureInitialized();
    if (_disposed) return;
    final clamped = positionMs < 0 ? 0 : positionMs;
    _completedEmitted = false;
    final seconds = (clamped / 1000.0).toStringAsFixed(4);
    await _backend.command(<String>['seek', seconds, 'absolute+exact']);
  }

  @override
  Future<void> setVolume(int volumePercent) async {
    await ensureInitialized();
    if (_disposed) return;
    final clamped = volumePercent.clamp(0, 100);
    await _backend.setVolume(clamped.toDouble());
  }

  @override
  Future<List<OutputDevice>> listOutputs() async {
    await ensureInitialized();
    if (_disposed) return const <OutputDevice>[];
    final raw = await _backend.getProperty('audio-device-list');
    return normalizeOutputs(_parseDeviceList(raw));
  }

  @override
  Future<void> switchOutput(String deviceId) async {
    await ensureInitialized();
    if (_disposed) return;
    final target = deviceId.trim().isEmpty ? autoDeviceId : deviceId.trim();
    _currentDeviceId = target;
    await _backend.setAudioDevice(target);
  }

  @override
  Future<String> currentAo() async {
    await ensureInitialized();
    if (_disposed) return '';
    return _backend.getProperty('current-ao');
  }

  @override
  Future<bool> applyFilterGraph(String? graph) async {
    await ensureInitialized();
    if (_disposed) return false;
    final trimmed = graph?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      try {
        await _backend.command(<String>['af', 'clr', '']);
        _lastValidFilterGraph = null;
        return true;
      } on Object {
        return false;
      }
    }

    final beforeErrorSeq = _filterErrorSeq;
    try {
      await _backend.command(<String>['af', 'set', trimmed]);
      await _clock.delay(_filterVerifyDelay);
      if (_disposed) return false;
      final activeAf = await _backend.getProperty('af');
      final hasError = _filterErrorSeq != beforeErrorSeq;
      if (hasError || !activeAf.contains('lavfi')) {
        await _rollbackFilterGraph();
        return false;
      }
      _lastValidFilterGraph = trimmed;
      return true;
    } on Object {
      await _rollbackFilterGraph();
      return false;
    }
  }

  Future<void> _rollbackFilterGraph() async {
    final prev = _lastValidFilterGraph;
    try {
      if (prev != null && prev.isNotEmpty) {
        await _backend.command(<String>['af', 'set', prev]);
      } else {
        await _backend.command(<String>['af', 'clr', '']);
      }
    } on Object {
      // Best-effort rollback when audio pipeline is already tearing down.
    }
  }

  void _onDuration(Duration duration) {
    if (_disposed || !_hasActiveMedia) return;
    final ms = duration.inMilliseconds;
    if (ms <= 0) return;
    _lastDurationMs = ms;
    if (!_readyEmitted) {
      _readyEmitted = true;
      _events.add(AudioReadyEvent(durationMs: ms));
    }
  }

  void _onPosition(Duration position) {
    if (_disposed || !_hasActiveMedia) return;
    final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    if (ms == _lastPositionMs) return;
    _lastPositionMs = ms;
    _events.add(
      AudioPositionEvent(positionMs: ms, durationMs: _lastDurationMs),
    );
  }

  void _onCompleted(bool completed) {
    if (_disposed || !_hasActiveMedia || !completed || _completedEmitted) {
      return;
    }
    _completedEmitted = true;
    _events.add(const AudioCompletedEvent());
  }

  void _onAudioParams(BackendAudioFormat params) {
    if (_disposed || !_hasActiveMedia) return;
    final rate = params.sampleRate ?? 0;
    final channels = params.channelCount ?? 0;
    if (rate <= 0 || channels <= 0) return;
    if (rate == _lastSampleRateHz && channels == _lastChannels) return;
    _lastSampleRateHz = rate;
    _lastChannels = channels;
    _events.add(AudioFormatEvent(sampleRateHz: rate, channels: channels));
  }

  void _onAudioDevices(List<OutputDevice> rawDevices) {
    if (_disposed) return;
    _devices.add(normalizeOutputs(rawDevices));
  }

  void _onError(String message) {
    if (_disposed) return;
    _emitSanitizedError(message, code: 'mpv_error');
  }

  void _onLog(BackendLogEntry entry) {
    if (_disposed) return;
    final level = entry.level.toLowerCase();
    if (level != 'error' && level != 'fatal') return;
    final prefix = entry.prefix.toLowerCase();
    final lowerText = entry.text.toLowerCase();
    if (lowerText.contains('lavfi') ||
        lowerText.contains('filter') ||
        prefix == 'af' ||
        prefix == 'lavfi') {
      _filterErrorSeq++;
    }
    if (prefix == 'ao' || prefix == 'wasapi') {
      _emitSanitizedError(entry.text, code: 'ao_$prefix');
    }
  }

  void _emitSanitizedError(String rawMessage, {String? code}) {
    final cleaned = sanitizeErrorMessage(rawMessage);
    if (cleaned.isEmpty || cleaned == _lastErrorEmitted) return;
    _lastErrorEmitted = cleaned;
    _events.add(AudioErrorEvent(message: cleaned, code: code));
  }

  /// Strips query parameters and userinfo from URLs before emitting errors.
  static String sanitizeErrorMessage(String raw) {
    var out = raw.trim();
    out = out.replaceAllMapped(_urlCredsPattern, (m) => '${m.group(1)}***@');
    out = out.replaceAllMapped(
      _urlQueryPattern,
      (m) => '${m.group(1)}?[redacted]',
    );
    return out;
  }

  static List<OutputDevice> normalizeOutputs(List<OutputDevice> raw) {
    final out = <OutputDevice>[];
    final seen = <String>{};
    OutputDevice? autoDevice;
    for (final device in raw) {
      if (device.id.isEmpty || !seen.add(device.id)) continue;
      if (device.id == autoDeviceId) {
        autoDevice = OutputDevice(
          id: autoDeviceId,
          description: device.description.isNotEmpty
              ? device.description
              : '自动选择默认设备',
          isDefault: true,
        );
      } else {
        out.add(device);
      }
    }
    return <OutputDevice>[
      autoDevice ??
          const OutputDevice(
            id: autoDeviceId,
            description: '自动选择默认设备',
            isDefault: true,
          ),
      ...out,
    ];
  }

  static List<OutputDevice> _parseDeviceList(String raw) {
    if (raw.trim().isEmpty) return const <OutputDevice>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <OutputDevice>[];
      final devices = <OutputDevice>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = item['name']?.toString() ?? '';
        if (id.isEmpty) continue;
        final desc = item['description']?.toString() ?? id;
        devices.add(
          OutputDevice(
            id: id,
            description: desc,
            isDefault: id == autoDeviceId,
          ),
        );
      }
      return devices;
    } on FormatException {
      return const <OutputDevice>[];
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    await _backend.dispose();
    await _events.close();
    await _devices.close();
  }
}
