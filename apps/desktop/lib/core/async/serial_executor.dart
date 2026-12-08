import 'dart:async';

import 'cancel_token.dart';

/// Serializes asynchronous tasks in FIFO order with generation tracking.
class SerialExecutor {
  int _generation = 0;
  Future<void> _tail = Future<void>.value();

  /// Monotonically increasing generation counter bumped by [invalidatePending].
  int get generation => _generation;

  /// Increments [generation] so queued or in-flight work can detect staleness.
  int invalidatePending() => ++_generation;

  /// Schedules [task] to execute after all previously queued tasks finish.
  ///
  /// Passes the generation captured when [run] was called. If [cancel] is
  /// cancelled before [task] begins, [task] is skipped and the returned future
  /// completes with [CancelledException].
  Future<T> run<T>(
    Future<T> Function(int generation) task, {
    CancelToken? cancel,
  }) {
    if (cancel != null && cancel.isCancelled) {
      return Future<T>.error(const CancelledException());
    }

    final enqueuedGeneration = _generation;
    final result = Completer<T>();
    var started = false;
    void Function()? unsubscribe;

    if (cancel != null) {
      unsubscribe = cancel.onCancel(() {
        if (!started && !result.isCompleted) {
          result.completeError(const CancelledException());
        }
      });
    }

    _tail = _tail.then((_) async {
      unsubscribe?.call();
      if (result.isCompleted) return;
      if (cancel != null && cancel.isCancelled) {
        result.completeError(const CancelledException());
        return;
      }
      started = true;
      try {
        final value = await task(enqueuedGeneration);
        if (!result.isCompleted) {
          result.complete(value);
        }
      } catch (error, stackTrace) {
        if (!result.isCompleted) {
          result.completeError(error, stackTrace);
        }
      }
    });

    return result.future;
  }
}
