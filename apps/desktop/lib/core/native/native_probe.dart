import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:smtc_windows/smtc_windows.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../sdk/qjs_bindings.dart';

class NativeProbeReport {
  const NativeProbeReport({
    required this.quickJsVersion,
    required this.quickJsSandboxOk,
    required this.quickJsTimeoutOk,
    required this.mpvVersion,
    required this.currentAo,
    required this.audioDeviceCount,
    required this.hasWasapiDevice,
    required this.supportedCodecs,
    required this.eqFilterGraphOk,
    required this.crossfeedFilterOk,
    required this.sqliteVersion,
    required this.sqliteRoundTripOk,
    required this.smtcInitializedOk,
    required this.notes,
  });

  final String quickJsVersion;
  final bool quickJsSandboxOk;
  final bool quickJsTimeoutOk;
  final String mpvVersion;
  final String currentAo;
  final int audioDeviceCount;
  final bool hasWasapiDevice;
  final Set<String> supportedCodecs;
  final bool eqFilterGraphOk;
  final bool crossfeedFilterOk;
  final String sqliteVersion;
  final bool sqliteRoundTripOk;
  final bool smtcInitializedOk;
  final List<String> notes;

  bool get allCoreChecksPassed =>
      quickJsSandboxOk &&
      quickJsTimeoutOk &&
      mpvVersion.isNotEmpty &&
      supportedCodecs.containsAll(const <String>['flac', 'alac', 'mp3', 'aac']) &&
      eqFilterGraphOk &&
      crossfeedFilterOk &&
      sqliteRoundTripOk &&
      smtcInitializedOk;

  Map<String, Object?> toJson() => <String, Object?>{
        'quickJsVersion': quickJsVersion,
        'quickJsSandboxOk': quickJsSandboxOk,
        'quickJsTimeoutOk': quickJsTimeoutOk,
        'mpvVersion': mpvVersion,
        'currentAo': currentAo,
        'audioDeviceCount': audioDeviceCount,
        'hasWasapiDevice': hasWasapiDevice,
        'supportedCodecs': supportedCodecs.toList()..sort(),
        'eqFilterGraphOk': eqFilterGraphOk,
        'crossfeedFilterOk': crossfeedFilterOk,
        'sqliteVersion': sqliteVersion,
        'sqliteRoundTripOk': sqliteRoundTripOk,
        'smtcInitializedOk': smtcInitializedOk,
        'notes': notes,
      };
}

/// Wave D1b hardware/native capability verification probe.
abstract final class NativeProbe {
  static Future<NativeProbeReport> run({String? qjsLibraryPath}) async {
    final notes = <String>[];
    final qjs = _probeQuickJs(qjsLibraryPath, notes);
    final mpv = await _probeMediaKit(notes);
    final db = _probeSqlite(notes);
    final smtcOk = await _probeSmtc(notes);

    return NativeProbeReport(
      quickJsVersion: qjs.version,
      quickJsSandboxOk: qjs.sandboxOk,
      quickJsTimeoutOk: qjs.timeoutOk,
      mpvVersion: mpv.version,
      currentAo: mpv.currentAo,
      audioDeviceCount: mpv.deviceCount,
      hasWasapiDevice: mpv.hasWasapi,
      supportedCodecs: mpv.codecs,
      eqFilterGraphOk: mpv.eqOk,
      crossfeedFilterOk: mpv.crossfeedOk,
      sqliteVersion: db.version,
      sqliteRoundTripOk: db.ok,
      smtcInitializedOk: smtcOk,
      notes: notes,
    );
  }

  static ({String version, bool sandboxOk, bool timeoutOk}) _probeQuickJs(
    String? libraryPath,
    List<String> notes,
  ) {
    final lib = QjsLibrary.open(libraryPath: libraryPath);
    final vm = QjsVm(
      library: lib,
      timeoutMs: 120,
      onHostCall: (op, payload) => '$op:$payload',
    );
    try {
      final version = vm.version;
      final sum = vm.eval(
        'globalThis.__probe = 0; Promise.resolve(40 + 2).then(v => { globalThis.__probe = v; }); "ok";',
      );
      final more = vm.pump(maxJobs: 16);
      final hostEcho = vm.eval('__ir_host_call("ping", "irisonic")');
      final sandboxCheck = vm.eval(
        'JSON.stringify({probe: globalThis.__probe, std: typeof std, os: typeof os})',
      );
      final decoded = jsonDecode(sandboxCheck) as Map<String, Object?>;
      final sandboxOk = sum == 'ok' &&
          !more &&
          hostEcho == 'ping:irisonic' &&
          decoded['probe'] == 42 &&
          decoded['std'] == 'undefined' &&
          decoded['os'] == 'undefined';

      var timeoutOk = false;
      try {
        vm.eval('while (true) {}');
      } on QjsException catch (error) {
        timeoutOk = error.isTimeout;
      }
      notes.add('QuickJS-NG $version sandbox=$sandboxOk timeout=$timeoutOk');
      return (version: version, sandboxOk: sandboxOk, timeoutOk: timeoutOk);
    } finally {
      vm.dispose();
    }
  }

  static Future<({
    String version,
    String currentAo,
    int deviceCount,
    bool hasWasapi,
    Set<String> codecs,
    bool eqOk,
    bool crossfeedOk,
  })> _probeMediaKit(List<String> notes) async {
    MediaKit.ensureInitialized();
    final player = Player(
      configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
    );
    final logs = <String>[];
    final logSub = player.stream.log.listen((entry) {
      logs.add('[${entry.level}] ${entry.prefix}: ${entry.text}');
    });

    final wavFile = await _writeSilentWav();
    try {
      final native = player.platform as NativePlayer;
      await native.waitForPlayerInitialization;
      await native.setProperty('vid', 'no');
      await native.setProperty('audio-exclusive', 'no');
      await native.setProperty('audio-fallback-to-null', 'no');
      await native.setProperty('gapless-audio', 'weak');

      final mpvVersion = await native.getProperty('mpv-version');
      final devicesRaw = await native.getProperty('audio-device-list');
      final devices = _parseJsonList(devicesRaw);
      final hasWasapi = devices.any((entry) {
        final name = entry['name']?.toString() ?? '';
        return name.startsWith('wasapi/');
      });

      final decodersRaw = await native.getProperty('decoder-list');
      final decoders = _parseJsonList(decodersRaw);
      final foundCodecs = <String>{};
      for (final entry in decoders) {
        final codec = entry['codec']?.toString().toLowerCase() ?? '';
        if (codec == 'flac' ||
            codec == 'alac' ||
            codec == 'mp3' ||
            codec == 'aac') {
          foundCodecs.add(codec);
        }
      }

      // Open a short silent stereo WAV so libmpv initializes AO + lavfi pipeline.
      await player.open(Media(wavFile.path), play: true);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final currentAo = await native.getProperty('current-ao');

      final eqOk = await _tryLiveFilterGraph(
        native,
        logs,
        'lavfi=[volume=volume=-1.5dB,equalizer=f=1000:t=o:w=1:g=3,extrastereo=m=1.25:c=0,alimiter=limit=0.89125:attack=1.5:release=80:level=0]',
      );
      final crossfeedOk = await _tryLiveFilterGraph(
        native,
        logs,
        'lavfi=[volume=volume=-1.0dB,crossfeed=strength=0.2:range=0.5:slope=0.5:level_in=0.9:level_out=1,alimiter=limit=0.89125:attack=1.5:release=80:level=0]',
      );
      await native.command(<String>['af', 'clr', '']);
      await player.stop();

      notes.add(
        'libmpv=$mpvVersion ao=$currentAo devices=${devices.length} wasapi=$hasWasapi codecs=$foundCodecs eq=$eqOk crossfeed=$crossfeedOk',
      );
      if (logs.isNotEmpty) {
        notes.add('mpvLogs=${logs.take(6).join(" | ")}');
      }
      return (
        version: mpvVersion,
        currentAo: currentAo,
        deviceCount: devices.length,
        hasWasapi: hasWasapi,
        codecs: foundCodecs,
        eqOk: eqOk,
        crossfeedOk: crossfeedOk,
      );
    } finally {
      await logSub.cancel();
      await player.dispose();
      if (wavFile.existsSync()) {
        try {
          wavFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  static Future<bool> _tryLiveFilterGraph(
    NativePlayer native,
    List<String> logs,
    String graph,
  ) async {
    final before = logs.length;
    try {
      await native.command(<String>['af', 'set', graph]);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final current = await native.getProperty('af');
      final newErrors = logs.skip(before).where((line) {
        final lower = line.toLowerCase();
        return lower.contains('error') &&
            (lower.contains('lavfi') ||
                lower.contains('af') ||
                lower.contains('filter'));
      });
      return current.contains('lavfi') && newErrors.isEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Generates a 1.5s stereo 44.1kHz 16-bit PCM silent WAV file in temp dir.
  static Future<File> _writeSilentWav() async {
    const sampleRate = 44100;
    const channels = 2;
    const bitsPerSample = 16;
    const numSamples = 66150;
    const dataSize = numSamples * channels * (bitsPerSample ~/ 8);
    final bytes = Uint8List(44 + dataSize);
    final header = ByteData.sublistView(bytes, 0, 44);

    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        bytes[offset + i] = s.codeUnitAt(i);
      }
    }

    writeAscii(0, 'RIFF');
    header.setUint32(4, 36 + dataSize, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * channels * 2, Endian.little);
    header.setUint16(32, channels * 2, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    writeAscii(36, 'data');
    header.setUint32(40, dataSize, Endian.little);

    final file = File(
      p.join(Directory.systemTemp.path, 'irisonic_probe_silence.wav'),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static List<Map<String, Object?>> _parseJsonList(String raw) {
    if (raw.trim().isEmpty) return const <Map<String, Object?>>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <Map<String, Object?>>[];
    return decoded
        .whereType<Map<Object?, Object?>>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .toList(growable: false);
  }

  static ({String version, bool ok}) _probeSqlite(List<String> notes) {
    final db = sqlite.sqlite3.openInMemory();
    try {
      final version = sqlite.sqlite3.version.libVersion;
      db.execute('PRAGMA foreign_keys = ON;');
      db.execute(
        'CREATE TABLE probe (id INTEGER PRIMARY KEY, label TEXT NOT NULL);',
      );
      db.execute(
        'INSERT INTO probe (id, label) VALUES (?, ?);',
        <Object?>[1, 'irisonic'],
      );
      final rows = db.select('SELECT label FROM probe WHERE id = 1;');
      final ok = rows.length == 1 && rows.first['label'] == 'irisonic';
      notes.add('SQLite $version roundTrip=$ok');
      return (version: version, ok: ok);
    } finally {
      db.close();
    }
  }

  static Future<bool> _probeSmtc(List<String> notes) async {
    try {
      await SMTCWindows.initialize();
      final smtc = SMTCWindows(
        metadata: const MusicMetadata(
          title: 'Irisonic Probe',
          artist: 'Irisonic',
        ),
        enabled: false,
      );
      await smtc.dispose();
      notes.add('SMTCWindows initialized and disposed cleanly');
      return true;
    } catch (error) {
      notes.add('SMTCWindows probe error: $error');
      return false;
    }
  }
}
