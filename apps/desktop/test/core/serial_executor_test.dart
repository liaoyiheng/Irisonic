import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/async/cancel_token.dart';
import 'package:irisonic_desktop/core/async/serial_executor.dart';
import 'package:irisonic_desktop/core/window/window_roles.dart';

void main() {
  group('CancelToken', () {
    test('notifies listeners once and invokes immediately when already cancelled', () {
      final token = CancelToken();
      var calls = 0;
      final unsub = token.onCancel(() => calls++);
      unsub();

      var activeCalls = 0;
      token.onCancel(() => activeCalls++);

      expect(token.isCancelled, isFalse);
      token.cancel();
      token.cancel();

      expect(token.isCancelled, isTrue);
      expect(calls, 0);
      expect(activeCalls, 1);
      expect(token.throwIfCancelled, throwsA(isA<CancelledException>()));

      var lateCalls = 0;
      token.onCancel(() => lateCalls++);
      expect(lateCalls, 1);
    });
  });

  group('SerialExecutor', () {
    test('runs tasks strictly in FIFO order even across errors', () async {
      final executor = SerialExecutor();
      final log = <String>[];

      final f1 = executor.run((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        log.add('first');
        return 1;
      });
      final f2 = executor.run((_) async {
        log.add('second-error');
        throw StateError('boom');
      });
      final f3 = executor.run((_) async {
        log.add('third');
        return 3;
      });

      expect(await f1, 1);
      await expectLater(f2, throwsStateError);
      expect(await f3, 3);
      expect(log, <String>['first', 'second-error', 'third']);
    });

    test('invalidatePending bumps generation so stale tasks detect invalidation', () async {
      final executor = SerialExecutor();
      final gate = Completer<void>();
      final seen = <(int, int)>[];

      final first = executor.run((gen) async {
        await gate.future;
        seen.add((gen, executor.generation));
      });
      final queued = executor.run((gen) async {
        seen.add((gen, executor.generation));
      });

      expect(executor.invalidatePending(), 1);
      final fresh = executor.run((gen) async {
        seen.add((gen, executor.generation));
      });

      gate.complete();
      await Future.wait(<Future<void>>[first, queued, fresh]);

      expect(seen, <(int, int)>[(0, 1), (0, 1), (1, 1)]);
    });

    test('skips tasks cancelled before start', () async {
      final executor = SerialExecutor();
      final preCancelled = CancelToken()..cancel();
      var ranPreCancelled = false;

      await expectLater(
        executor.run((_) async {
          ranPreCancelled = true;
        }, cancel: preCancelled),
        throwsA(isA<CancelledException>()),
      );
      expect(ranPreCancelled, isFalse);

      final gate = Completer<void>();
      final first = executor.run((_) => gate.future);

      final queuedToken = CancelToken();
      var ranQueued = false;
      final second = executor.run((_) async {
        ranQueued = true;
      }, cancel: queuedToken);

      queuedToken.cancel();
      await expectLater(second, throwsA(isA<CancelledException>()));

      gate.complete();
      await first;
      expect(ranQueued, isFalse);
    });
  });

  group('WindowRoles', () {
    test('parses CLI roles and serializes WindowIpcEnvelope', () {
      expect(parseWindowRole(const <String>[]), WindowRole.primary);
      expect(
        parseWindowRole(const <String>['--role=mini-player']),
        WindowRole.miniPlayer,
      );
      expect(
        parseWindowRole(const <String>['--role', 'desktop_lyrics']),
        WindowRole.desktopLyrics,
      );
      expect(
        parseWindowRole(const <String>['--mini-player']),
        WindowRole.miniPlayer,
      );

      const env = WindowIpcEnvelope(
        type: 'snapshot',
        payload: <String, Object?>{'rev': 3},
      );
      expect(WindowIpcEnvelope.fromMap(env.toMap()), env);
    });
  });
}
