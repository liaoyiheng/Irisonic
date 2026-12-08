import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/system/desktop_system_bridge.dart';
import 'package:irisonic_desktop/core/system/win32_window_ffi.dart';
import 'package:irisonic_desktop/core/window/window_ipc_hub.dart';

import '../audio/audio_test_fakes.dart';

void main() {
  test('projection only exposes approved metadata and centers 50 tracks', () {
    final queue = List.generate(100, (i) => makeTestTrack('$i'));
    const track = MusicInfo(
      id: '60',
      name: 'Track',
      meta: MusicMeta(
        picUrl: 'https://cover.example.test/cover.jpg',
        filePath: r'C:\private\track.mp3',
        ext: 'private script',
        qualityMap: {
          '128k': {'url': 'https://stream.example.test/private'},
        },
      ),
    );
    queue[60] = track;
    final projection = ProjectionSnapshot.fromPlayback(
      PlaybackSnapshot(queue: queue, currentTrack: track, currentIndex: 60),
    );
    expect(projection.queueWindow.map((item) => item.id), [
      for (var i = 35; i < 85; i++) '$i',
    ]);
    expect(projection.currentIndex, 60);
    final wire = projection.toMap();
    expect(wire['currentTrack'], {
      'id': '60',
      'name': 'Track',
      'singer': '',
      'albumName': '',
      'picUrl': 'https://cover.example.test/cover.jpg',
      'source': 'wy',
      'interval': null,
    });
    expect(wire.toString(), isNot(contains('private')));
  });

  test('artwork projection strips URL credentials and local file paths', () {
    expect(
      ProjectionTrack.fromTrack(
        const MusicInfo(
          id: 'track',
          name: 'Track',
          meta: MusicMeta(
            picUrl: 'https://name:secret@cover.test/art?token=secret#secret',
          ),
        ),
      ).picUrl,
      'https://cover.test/art',
    );
    expect(
      ProjectionTrack.fromTrack(
        const MusicInfo(
          id: 'track',
          name: 'Track',
          meta: MusicMeta(picUrl: 'file:///C:/private/art.png'),
        ),
      ).picUrl,
      isNull,
    );
  });

  test('rejects payloads with an unsupported version or invalid fields', () {
    expect(
      () => WindowIpcProtocol.parseHello(
        const WindowIpcEnvelope(
          v: 2,
          type: 'hello',
          payload: {
            'windowId': 'child',
            'role': 'miniPlayer',
            'lastRevision': 0,
          },
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => WindowIpcProtocol.parseHello(
        const WindowIpcEnvelope(
          type: 'hello',
          payload: {
            'windowId': 'child',
            'role': 'miniPlayer',
            'lastRevision': '0',
          },
        ),
      ),
      throwsFormatException,
    );
  });

  group('in-memory window IPC', () {
    late _TestLink link;
    late _Playback playback;
    late PrimaryWindowIpcHost host;
    late SecondaryWindowIpcClient client;
    late int milliseconds;
    late List<String> uiCalls;

    setUp(() async {
      link = _TestLink();
      playback = _Playback();
      uiCalls = [];
      milliseconds = 0;
      host = PrimaryWindowIpcHost(
        transport: link.endpoint('primary'),
        playback: playback,
        elapsed: () => Duration(milliseconds: milliseconds),
        commandCacheCapacity: 2,
        onToggleLyricsLock: () => uiCalls.add('lock'),
        onFocusPrimary: () => uiCalls.add('focus'),
        onSetMiniPlayerMode: (mode) => uiCalls.add(mode),
      );
      client = SecondaryWindowIpcClient(
        transport: link.endpoint('child'),
        primaryWindowId: 'primary',
        role: WindowRole.miniPlayer,
      );
      await host.start();
    });

    tearDown(() async {
      await client.dispose();
      await host.dispose();
      await playback.dispose();
    });

    test(
      'hello loads the initial snapshot and later updates carry lyrics',
      () async {
        await client.connect();
        expect(client.snapshot.value.revision, 4);
        expect(client.snapshot.value.currentTrack?.name, 'Track');
        await host.publishLyrics(
          ProjectionLyricSnapshot(
            text: 'now',
            translation: 'translated',
            romaji: 'romaji',
            nextLineText: 'next',
            timelineOffsetMs: -25,
            words: const [
              LyricWord(startMs: 250, durationMs: 100, text: 'now'),
            ],
          ),
          locked: true,
        );
        final snapshot = client.snapshot.value;
        expect(snapshot.revision, 5);
        expect(snapshot.lyricsLocked, isTrue);
        expect(snapshot.lyrics?.toMap(), {
          'text': 'now',
          'translation': 'translated',
          'romaji': 'romaji',
          'nextLineText': 'next',
          'timelineOffsetMs': -25,
          'words': [
            {'startMs': 250, 'durationMs': 100, 'text': 'now'},
          ],
        });
      },
    );

    test(
      'an update delivered while hello is in flight wins over its ack',
      () async {
        final began = Completer<void>();
        final release = Completer<void>();
        link.holdHelloAck = (ack) async {
          began.complete();
          await release.future;
          return ack;
        };
        final connecting = client.connect();
        await began.future;
        playback.snapshot.value = playback.snapshot.value.copyWith(
          revision: 5,
          volumePercent: 24,
        );
        await Future<void>.delayed(Duration.zero);
        release.complete();
        await connecting;
        expect(client.snapshot.value.revision, 5);
        expect(client.snapshot.value.volumePercent, 24);
      },
    );

    test(
      'stale, equal and wrong-session updates leave the projection alone',
      () async {
        await client.connect();
        for (final (session, revision) in [
          (host.sessionId, 3),
          (host.sessionId, 4),
          ('other', 99),
        ]) {
          final stale = ProjectionSnapshot.fromPlayback(
            PlaybackSnapshot(revision: revision),
          );
          await link
              .endpoint('primary')
              .send('child', WindowIpcProtocol.update(session, stale));
        }
        expect(client.snapshot.value.revision, 4);
        expect(client.snapshot.value.currentTrack?.id, 'track');
      },
    );

    test('position ticks use at most 10 Hz and clock applies immediately on state change', () async {
      await client.connect();
      playback.setPosition(100);
      expect(client.snapshot.value.positionMs, 100);
      milliseconds = 99;
      playback.setPosition(199);
      expect(client.snapshot.value.positionMs, 100);
      milliseconds = 100;
      playback.setPosition(200);
      expect(client.snapshot.value.positionMs, 200);
      expect(client.snapshot.value.revision, 4);
      milliseconds = 101;
      await host.publishClock(
        playbackGeneration: 2,
        positionMs: 35,
        durationMs: 9000,
        playing: true,
      );
      expect(client.snapshot.value.positionMs, 35);
      expect(client.snapshot.value.durationMs, 9000);
      expect(client.snapshot.value.isPlaying, isTrue);
      milliseconds = 102;
      await host.publishClock(
        playbackGeneration: 2,
        positionMs: 40,
        durationMs: 9000,
        playing: false,
      );
      expect(client.snapshot.value.positionMs, 40);
      expect(client.snapshot.value.isPlaying, isFalse);
      await link
          .endpoint('primary')
          .send(
            'child',
            WindowIpcProtocol.clock(
              sessionId: host.sessionId,
              playbackGeneration: 1,
              positionMs: 700,
              durationMs: 9000,
              playing: true,
              rate: 1,
            ),
          );
      expect(client.snapshot.value.positionMs, 40);
    });

    test('duplicate commands share in-flight and completed results with LRU eviction', () async {
      await client.connect();
      final sent = Completer<void>();
      final release = Completer<void>();
      playback.onDispatch = () async {
        if (!sent.isCompleted) sent.complete();
        await release.future;
      };
      Future<Object?> request(String id) => link
          .endpoint('child')
          .send(
            'primary',
            WindowIpcProtocol.command(
              sessionId: host.sessionId,
              windowId: 'child',
              requestId: id,
              op: 'next',
            ),
          );
      final first = request('once');
      await sent.future;
      final second = request('once');
      release.complete();
      expect(await first, {'requestId': 'once', 'ok': true, 'revision': 4});
      expect(await second, await first);
      expect(await request('once'), await first);
      expect(playback.commands, hasLength(1));
      await request('evict-me');
      await request('once');
      await request('third');
      await request('once');
      expect(playback.commands.map((item) => item.requestId), [
        'once',
        'evict-me',
        'third',
      ]);
      await request('evict-me');
      expect(playback.commands.last.requestId, 'evict-me');
      expect(playback.commands, hasLength(4));
    });

    test(
      'forwards typed playback commands and rejects malformed args',
      () async {
        await client.connect();
        final ack = await client.sendCommand('seek', {'positionMs': 830});
        expect(ack.ok, isTrue);
        expect((playback.commands.single as SeekCommand).positionMs, 830);
        final invalid = await client.sendCommand('seek', {'positionMs': -1});
        expect(invalid.requestId, isNot(ack.requestId));
        expect(invalid.ok, isFalse);
        expect(playback.commands, hasLength(1));
      },
    );

    test('routes window UI commands and closes the registered child', () async {
      await client.connect();
      expect((await client.sendCommand('toggleLyricsLock')).ok, isTrue);
      expect((await client.sendCommand('focusPrimary')).ok, isTrue);
      expect(
        (await client.sendCommand('setMiniPlayerMode', {'mode': 'compact'})).ok,
        isTrue,
      );
      expect(uiCalls, ['lock', 'focus', 'compact']);
      await host.closeAllChildren();
      expect(link.closed, ['child']);
      expect(playback.commands, isEmpty);
    });
  });

  test('restored bounds stay fully visible on an offset monitor', () {
    const area = Rect.fromLTWH(-1600, 40, 1600, 900);
    expect(
      RectClampHelper.clamp(const Rect.fromLTWH(-150, -100, 300, 320), area),
      const Rect.fromLTWH(-300, 40, 300, 320),
    );
    expect(
      RectClampHelper.clamp(const Rect.fromLTWH(600, 30, 1800, 1000), area),
      area,
    );
  });

  test('Win32 hotkey probe detects a chord owned by another registration', () {
    final user32 = DynamicLibrary.open('user32.dll');
    final register = user32
        .lookupFunction<
          Int32 Function(IntPtr, Int32, Uint32, Uint32),
          int Function(int, int, int, int)
        >('RegisterHotKey', isLeaf: true);
    final unregister = user32
        .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
          'UnregisterHotKey',
          isLeaf: true,
        );
    const id = 0x6721, modifiers = 0x7, f10 = 0x79;
    expect(register(0, id, modifiers, f10), 1);
    try {
      expect(Win32WindowFfi.hotkeyRegistrationError(f10, modifiers), 1409);
    } finally {
      expect(unregister(0, id), 1);
    }
    expect(Win32WindowFfi.hotkeyRegistrationError(f10, modifiers), isNull);
  }, skip: !Platform.isWindows);

  test('Win32 names reject a second mutex until the owner closes it', () {
    final name = 'Local\\IrisonicDesktopTest_$pid';
    final first = SingleInstanceMutex.acquire(name: name);
    addTearDown(first.dispose);
    expect(first.isPrimary, isTrue);
    final duplicate = SingleInstanceMutex.acquire(name: name);
    addTearDown(duplicate.dispose);
    expect(duplicate.isPrimary, isFalse);
    first.dispose();
    final afterRelease = SingleInstanceMutex.acquire(name: name);
    addTearDown(afterRelease.dispose);
    expect(afterRelease.isPrimary, isTrue);
  }, skip: !Platform.isWindows);

  test(
    'shutdown shares concurrent calls and continues in order after a failure',
    () async {
      final order = <String>[];
      final release = Completer<void>();
      final coordinator = DesktopShutdownCoordinator(
        unbindHotkeys: () async {
          order.add('hotkeys');
          await release.future;
        },
        closeChildren: () => order.add('children'),
        checkpoint: () {
          order.add('checkpoint');
          throw StateError('database busy');
        },
        disposeSmtc: () => order.add('SMTC'),
        disposeAudio: () => order.add('audio'),
        disposeSdk: () => order.add('SDK'),
        disposeDb: () => order.add('DB'),
      );
      final first = coordinator.shutdown();
      final second = coordinator.shutdown();
      release.complete();
      final failures = await first;
      expect(await second, failures);
      expect(order, [
        'hotkeys',
        'children',
        'checkpoint',
        'SMTC',
        'audio',
        'SDK',
        'DB',
      ]);
      expect(failures.keys, ['checkpoint']);
      expect(failures.values.single, isA<StateError>());
    },
  );
}

class _TestLink {
  final handlers = <String, WindowIpcHandler>{};
  final closed = <String>[];
  Future<Object?> Function(Object?)? holdHelloAck;

  WindowIpcTransport endpoint(String id) => _MemoryTransport(this, id);
}

class _MemoryTransport implements WindowIpcTransport {
  _MemoryTransport(this.link, this.windowId);

  final _TestLink link;
  @override
  final String windowId;

  @override
  Future<void> setHandler(WindowIpcHandler? handler) async {
    if (handler == null) {
      link.handlers.remove(windowId);
    } else {
      link.handlers[windowId] = handler;
    }
  }

  @override
  Future<Object?> send(String targetWindowId, WindowIpcEnvelope message) async {
    final result = await link.handlers[targetWindowId]!(
      WindowIpcEnvelope.fromMap(message.toMap()),
    );
    final hold = link.holdHelloAck;
    return message.type == 'hello' && hold != null
        ? await hold(result)
        : result;
  }

  @override
  Future<void> closeWindow(String targetWindowId) async {
    link.closed.add(targetWindowId);
  }
}

class _Playback implements PlaybackCommands {
  @override
  final ValueNotifier<PlaybackSnapshot> snapshot = ValueNotifier(
    PlaybackSnapshot(revision: 4, currentTrack: makeTestTrack('track')),
  );
  final commands = <PlaybackCommand>[];
  Future<void> Function()? onDispatch;

  void setPosition(int positionMs) {
    snapshot.value = snapshot.value.copyWith(
      revision: snapshot.value.revision + 1,
      positionMs: positionMs,
    );
  }

  @override
  Future<CommandAck> dispatch(PlaybackCommand command) async {
    commands.add(command);
    await onDispatch?.call();
    return CommandAck(ok: true, revision: snapshot.value.revision);
  }

  @override
  Future<void> dispose() async => snapshot.dispose();
}
