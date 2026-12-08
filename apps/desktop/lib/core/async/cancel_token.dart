/// Exception thrown when an asynchronous operation is aborted via [CancelToken].
class CancelledException implements Exception {
  const CancelledException([this.message = 'Operation was cancelled']);

  final String message;

  @override
  String toString() => 'CancelledException: $message';
}

/// Cooperative cancellation token for async workflows.
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// Whether [cancel] has been called on this token.
  bool get isCancelled => _cancelled;

  /// Marks this token cancelled and notifies registered listeners once.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }

  /// Throws [CancelledException] if this token has been cancelled.
  void throwIfCancelled() {
    if (_cancelled) {
      throw const CancelledException();
    }
  }

  /// Registers [listener] to run on cancellation and returns an unsubscribe
  /// callback. Invokes [listener] immediately if already cancelled.
  void Function() onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
      return _noop;
    }
    var active = true;
    void wrapped() {
      if (!active) return;
      active = false;
      listener();
    }

    _listeners.add(wrapped);
    return () {
      if (!active) return;
      active = false;
      _listeners.remove(wrapped);
    };
  }

  static void _noop() {}
}
