import 'dart:async';

import '../async/cancel_token.dart';

/// Abstraction for timers and wall-clock time so audio components remain
/// deterministic under unit tests.
class AudioClock {
  const AudioClock({
    this._now,
    this._delay,
    this._periodic,
  });

  final DateTime Function()? _now;
  final Future<void> Function(Duration duration)? _delay;
  final TimerHandle Function(Duration interval, void Function() onTick)?
  _periodic;

  DateTime now() => _now != null ? _now() : DateTime.now();

  Future<void> delay(Duration duration) =>
      _delay != null ? _delay(duration) : Future<void>.delayed(duration);

  TimerHandle startPeriodic(Duration interval, void Function() onTick) {
    if (_periodic != null) {
      return _periodic(interval, onTick);
    }
    return _RealTimerHandle(Timer.periodic(interval, (_) => onTick()));
  }

  /// Races [action] against [timeout] and optional [cancel].
  ///
  /// Returns `null` if [timeout] elapses first, throws [CancelledException] if
  /// [cancel] is triggered, or completes with [action]'s result/error.
  Future<T?> runWithTimeout<T>(
    Future<T> Function() action,
    Duration timeout, {
    CancelToken? cancel,
  }) {
    if (cancel != null && cancel.isCancelled) {
      return Future<T?>.error(const CancelledException());
    }
    final completer = Completer<T?>();
    var settled = false;
    void Function()? unsubCancel;

    void finishValue(T? value) {
      if (settled) return;
      settled = true;
      unsubCancel?.call();
      if (!completer.isCompleted) completer.complete(value);
    }

    void finishError(Object error, StackTrace stack) {
      if (settled) return;
      settled = true;
      unsubCancel?.call();
      if (!completer.isCompleted) completer.completeError(error, stack);
    }

    if (cancel != null) {
      unsubCancel = cancel.onCancel(() {
        finishError(const CancelledException(), StackTrace.current);
      });
    }

    delay(timeout).then(
      (_) => finishValue(null),
      onError: finishError,
    );

    try {
      action().then(finishValue, onError: finishError);
    } catch (error, stack) {
      finishError(error, stack);
    }

    return completer.future;
  }
}

/// Cancellable handle for periodic timers created by [AudioClock].
abstract interface class TimerHandle {
  bool get isActive;
  void cancel();
}

class _RealTimerHandle implements TimerHandle {
  _RealTimerHandle(this._timer);

  final Timer _timer;

  @override
  bool get isActive => _timer.isActive;

  @override
  void cancel() => _timer.cancel();
}
