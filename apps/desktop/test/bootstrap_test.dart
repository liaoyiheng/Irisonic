import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:irisonic_desktop/core/window/window_roles.dart';

class _FakeAudioPort implements AudioPort {
  final StreamController<AudioEvent> _events =
      StreamController<AudioEvent>.broadcast();
  bool disposed = false;

  @override
  Stream<AudioEvent> get events => _events.stream;

  @override
  Future<void> open(ResolvedAudio source, {int initialPositionMs = 0}) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(int positionMs) async {}

  @override
  Future<void> setVolume(int volumePercent) async {}

  @override
  Future<List<OutputDevice>> listOutputs() async => const <OutputDevice>[];

  @override
  Future<void> switchOutput(String deviceId) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

class _FakeCatalogPort implements CatalogPort {
  bool disposed = false;

  @override
  Future<JsonObject> dispatch(
    String action, [
    JsonObject params = const <String, Object?>{},
  ]) async => const <String, Object?>{};

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeUserSourcePort implements UserSourcePort {
  final ValueNotifier<UserSourceStatus> _status =
      ValueNotifier<UserSourceStatus>(UserSourceStatus.idle);
  bool disposed = false;

  @override
  ValueListenable<UserSourceStatus> get status => _status;

  @override
  Future<void> activate(UserScript script) async {}

  @override
  Future<void> unload() async {}

  @override
  Future<UserSourceStatus> awaitInitialized({Duration? timeout}) async =>
      _status.value;

  @override
  bool supportsAction(String source, String action) => false;

  @override
  Future<String?> getMusicUrl(MusicInfo track, String quality) async => null;

  @override
  Future<LyricData?> getLyricOverride(MusicInfo track) async => null;

  @override
  Future<String?> getPicOverride(MusicInfo track) async => null;

  @override
  Future<void> dispose() async {
    disposed = true;
    _status.dispose();
  }
}

void main() {
  test('secondary_role_does_not_open_primary_ports', () async {
    var factoryCalls = 0;

    Future<PrimaryRuntimePorts> factory() async {
      factoryCalls++;
      return PrimaryRuntimePorts(playback: InMemoryPlaybackCommands());
    }

    final mini = await AppBootstrap.start(
      WindowRole.miniPlayer,
      primaryPortsFactory: factory,
    );
    final lyrics = await AppBootstrap.start(
      WindowRole.desktopLyrics,
      primaryPortsFactory: factory,
    );

    expect(factoryCalls, 0);
    expect(mini.primaryPorts, isNull);
    expect(lyrics.primaryPorts, isNull);

    await mini.dispose();
    await lyrics.dispose();
  });

  test('primary_role_opens_and_disposes_ports', () async {
    var factoryCalls = 0;
    final playback = InMemoryPlaybackCommands();
    final audio = _FakeAudioPort();
    final catalog = _FakeCatalogPort();
    final userSource = _FakeUserSourcePort();

    final bootstrap = await AppBootstrap.start(
      WindowRole.primary,
      primaryPortsFactory: () async {
        factoryCalls++;
        return PrimaryRuntimePorts(
          playback: playback,
          audio: audio,
          catalog: catalog,
          userSource: userSource,
        );
      },
    );

    expect(factoryCalls, 1);
    expect(bootstrap.primaryPorts, isNotNull);
    expect(bootstrap.primaryPorts!.playback, same(playback));

    await bootstrap.dispose();

    expect(audio.disposed, isTrue);
    expect(catalog.disposed, isTrue);
    expect(userSource.disposed, isTrue);

    final afterDispose = await playback.dispatch(
      const TogglePlayPauseCommand(),
    );
    expect(afterDispose.ok, isFalse);
  });

  test('parseWindowRole_parses_cli_args', () {
    expect(parseWindowRole(const <String>[]), WindowRole.primary);
    expect(
      parseWindowRole(const <String>['--role=mini_player']),
      WindowRole.miniPlayer,
    );
    expect(
      parseWindowRole(const <String>['--role=desktop_lyrics']),
      WindowRole.desktopLyrics,
    );
  });
}
