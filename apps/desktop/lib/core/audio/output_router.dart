import 'dart:async';

import 'package:flutter/foundation.dart';

import 'audio_clock.dart';
import 'audio_port.dart';
import 'media_kit_backend.dart';

/// Coordinates WASAPI output discovery, hotplug fallback to `auto`, and
/// bounded device switching across dual audio slots.
class OutputRouter {
  OutputRouter({
    required List<AudioPort> ports,
    this._clock = const AudioClock(),
    this.switchTimeout = const Duration(seconds: 2),
    String initialPreferredId = autoDeviceId,
  }) : _ports = List<AudioPort>.of(ports),
       _preferredOutputId = ValueNotifier<String>(
         initialPreferredId.isEmpty ? autoDeviceId : initialPreferredId,
       ),
       _activeOutputId = ValueNotifier<String>(autoDeviceId),
       _preferredUnavailable = ValueNotifier<bool>(false),
       _outputDevices = ValueNotifier<List<OutputDevice>>(const <OutputDevice>[
         OutputDevice(
           id: autoDeviceId,
           description: '自动选择默认设备',
           isDefault: true,
         ),
       ]);

  static const String autoDeviceId = 'auto';

  final List<AudioPort> _ports;
  final AudioClock _clock;
  final Duration switchTimeout;

  final ValueNotifier<List<OutputDevice>> _outputDevices;
  final ValueNotifier<String> _preferredOutputId;
  final ValueNotifier<String> _activeOutputId;
  final ValueNotifier<bool> _preferredUnavailable;
  final List<StreamSubscription<List<OutputDevice>>> _subs =
      <StreamSubscription<List<OutputDevice>>>[];

  void Function(String previousPreferredId)? _onPreferredLost;
  bool _disposed = false;

  ValueListenable<List<OutputDevice>> get outputDevices => _outputDevices;
  ValueListenable<String> get preferredOutputId => _preferredOutputId;
  ValueListenable<String> get activeOutputId => _activeOutputId;
  ValueListenable<bool> get preferredUnavailable => _preferredUnavailable;

  /// Starts listening for device-list changes on ports that implement
  /// [OutputEventsAudioPort].
  void startObserving({void Function(String previousPreferredId)? onPreferredLost}) {
    _onPreferredLost = onPreferredLost;
    if (_subs.isNotEmpty) return;
    for (final port in _ports) {
      if (port is OutputEventsAudioPort) {
        _subs.add(port.outputDevicesStream.listen(_handleDeviceListUpdate));
      }
    }
  }

  /// Queries [listOutputs] on the first port and updates [outputDevices].
  Future<List<OutputDevice>> refreshOutputs() async {
    if (_disposed || _ports.isEmpty) return _outputDevices.value;
    final devices = await _ports.first.listOutputs();
    if (_disposed) return _outputDevices.value;
    _handleDeviceListUpdate(devices);
    return _outputDevices.value;
  }

  /// Applies a user-requested output device selection across all slots.
  ///
  /// If [deviceId] is not `'auto'` and is absent from available devices, falls
  /// back to `'auto'` at runtime while preserving [preferredOutputId] and
  /// flagging [preferredUnavailable] as `true`.
  Future<String> selectOutput(String deviceId) async {
    if (_disposed) return _activeOutputId.value;
    final requested = deviceId.trim().isEmpty ? autoDeviceId : deviceId.trim();
    _preferredOutputId.value = requested;

    if (requested == autoDeviceId) {
      _preferredUnavailable.value = false;
      await _switchAllSlots(autoDeviceId);
      _activeOutputId.value = autoDeviceId;
      return autoDeviceId;
    }

    var devices = _outputDevices.value;
    if (!devices.any((d) => d.id == requested) && _ports.isNotEmpty) {
      devices = await _ports.first.listOutputs();
      if (_disposed) return _activeOutputId.value;
      _outputDevices.value = devices;
    }

    final available = devices.any((d) => d.id == requested);
    if (!available) {
      _preferredUnavailable.value = true;
      await _switchAllSlots(autoDeviceId);
      _activeOutputId.value = autoDeviceId;
      return autoDeviceId;
    }

    _preferredUnavailable.value = false;
    await _switchAllSlots(requested);
    _activeOutputId.value = requested;
    return requested;
  }

  /// Forces all slots onto `'auto'` while keeping [preferredOutputId] and
  /// marking [preferredUnavailable] when the preferred device is non-auto.
  Future<void> fallbackToAuto({bool markPreferredUnavailable = true}) async {
    if (_disposed) return;
    if (markPreferredUnavailable &&
        _preferredOutputId.value != autoDeviceId) {
      _preferredUnavailable.value = true;
    }
    await _switchAllSlots(autoDeviceId);
    _activeOutputId.value = autoDeviceId;
  }

  void _handleDeviceListUpdate(List<OutputDevice> devices) {
    if (_disposed) return;
    final normalized = _ensureAutoIncluded(devices);
    _outputDevices.value = normalized;

    final preferred = _preferredOutputId.value;
    if (preferred == autoDeviceId) {
      _preferredUnavailable.value = false;
      return;
    }

    final present = normalized.any((d) => d.id == preferred);
    if (!present) {
      final wasActiveOrAvailable =
          !_preferredUnavailable.value || _activeOutputId.value != autoDeviceId;
      _preferredUnavailable.value = true;
      if (wasActiveOrAvailable) {
        _onPreferredLost?.call(preferred);
      }
      return;
    }

    // Preferred device returned: list it as available again, but do not
    // auto-steal away from runtime `auto` until the user explicitly switches.
    _preferredUnavailable.value = false;
  }

  Future<void> _switchAllSlots(String targetId) async {
    await Future.wait(
      _ports.map(
        (port) => _clock
            .runWithTimeout<void>(
              () => port.switchOutput(targetId),
              switchTimeout,
            )
            .catchError((Object _) => null),
      ),
    );
  }

  static List<OutputDevice> _ensureAutoIncluded(List<OutputDevice> devices) {
    final hasAuto = devices.any((d) => d.id == autoDeviceId);
    if (hasAuto) return List<OutputDevice>.unmodifiable(devices);
    return List<OutputDevice>.unmodifiable(<OutputDevice>[
      const OutputDevice(
        id: autoDeviceId,
        description: '自动选择默认设备',
        isDefault: true,
      ),
      ...devices,
    ]);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _outputDevices.dispose();
    _preferredOutputId.dispose();
    _activeOutputId.dispose();
    _preferredUnavailable.dispose();
  }
}
