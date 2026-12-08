import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

final class IrSlice extends Struct {
  external Pointer<Uint8> ptr;

  @Size()
  external int len;
}

final class IrBuffer extends Struct {
  external Pointer<Uint8> ptr;

  @Size()
  external int len;
}

final class IrQjsConfig extends Struct {
  @Size()
  external int memoryLimitBytes;

  @Size()
  external int stackLimitBytes;

  @Uint32()
  external int timeoutMs;
}

final class IrQjsHandle extends Opaque {}

typedef _IrHostCallbackNative = Int32 Function(
  Pointer<Void> hostData,
  IrSlice op,
  IrSlice payload,
  Pointer<IrBuffer> outResult,
);

typedef _IrQjsVersionNative = Pointer<Utf8> Function();
typedef _IrQjsVersionDart = Pointer<Utf8> Function();

typedef _IrQjsAllocNative = Pointer<Uint8> Function(Size size);
typedef _IrQjsAllocDart = Pointer<Uint8> Function(int size);

typedef _IrQjsFreeNative = Void Function(IrBuffer buffer);
typedef _IrQjsFreeDart = void Function(IrBuffer buffer);

typedef _IrQjsCreateNative = Pointer<IrQjsHandle> Function(
  Pointer<IrQjsConfig> config,
  Pointer<NativeFunction<_IrHostCallbackNative>> host,
  Pointer<Void> hostData,
);
typedef _IrQjsCreateDart = Pointer<IrQjsHandle> Function(
  Pointer<IrQjsConfig> config,
  Pointer<NativeFunction<_IrHostCallbackNative>> host,
  Pointer<Void> hostData,
);

typedef _IrQjsEvalNative = Int32 Function(
  Pointer<IrQjsHandle> vm,
  IrSlice source,
  IrSlice name,
  Pointer<IrBuffer> result,
);
typedef _IrQjsEvalDart = int Function(
  Pointer<IrQjsHandle> vm,
  IrSlice source,
  IrSlice name,
  Pointer<IrBuffer> result,
);

typedef _IrQjsCallNative = Int32 Function(
  Pointer<IrQjsHandle> vm,
  IrSlice globalName,
  IrSlice argsJson,
  Pointer<IrBuffer> result,
);
typedef _IrQjsCallDart = int Function(
  Pointer<IrQjsHandle> vm,
  IrSlice globalName,
  IrSlice argsJson,
  Pointer<IrBuffer> result,
);

typedef _IrQjsPumpNative = Int32 Function(
  Pointer<IrQjsHandle> vm,
  Uint32 maxJobs,
  Pointer<IrBuffer> error,
);
typedef _IrQjsPumpDart = int Function(
  Pointer<IrQjsHandle> vm,
  int maxJobs,
  Pointer<IrBuffer> error,
);

typedef _IrQjsDestroyNative = Void Function(Pointer<IrQjsHandle> vm);
typedef _IrQjsDestroyDart = void Function(Pointer<IrQjsHandle> vm);

/// Status codes returned by `irisonic_qjs.dll`.
abstract final class IrQjsStatus {
  static const int ok = 0;
  static const int moreJobs = 1;
  static const int errException = -1;
  static const int errTimeout = -2;
  static const int errInvalid = -3;
  static const int errOom = -4;
}

class QjsException implements Exception {
  const QjsException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isTimeout => statusCode == IrQjsStatus.errTimeout;

  @override
  String toString() => 'QjsException($statusCode): $message';
}

typedef QjsHostHandler = String Function(String op, String payload);

/// Low-level FFI symbol table for `irisonic_qjs.dll`.
class QjsLibrary {
  QjsLibrary._(DynamicLibrary lib)
      : _version = lib.lookupFunction<_IrQjsVersionNative, _IrQjsVersionDart>(
          'ir_qjs_version',
        ),
        _alloc = lib.lookupFunction<_IrQjsAllocNative, _IrQjsAllocDart>(
          'ir_qjs_alloc',
        ),
        _free = lib.lookupFunction<_IrQjsFreeNative, _IrQjsFreeDart>(
          'ir_qjs_free',
        ),
        _create = lib.lookupFunction<_IrQjsCreateNative, _IrQjsCreateDart>(
          'ir_qjs_create',
        ),
        _eval = lib.lookupFunction<_IrQjsEvalNative, _IrQjsEvalDart>(
          'ir_qjs_eval',
        ),
        _call = lib.lookupFunction<_IrQjsCallNative, _IrQjsCallDart>(
          'ir_qjs_call',
        ),
        _pump = lib.lookupFunction<_IrQjsPumpNative, _IrQjsPumpDart>(
          'ir_qjs_pump',
        ),
        _destroy = lib.lookupFunction<_IrQjsDestroyNative, _IrQjsDestroyDart>(
          'ir_qjs_destroy',
        );

  final _IrQjsVersionDart _version;
  final _IrQjsAllocDart _alloc;
  final _IrQjsFreeDart _free;
  final _IrQjsCreateDart _create;
  final _IrQjsEvalDart _eval;
  final _IrQjsCallDart _call;
  final _IrQjsPumpDart _pump;
  final _IrQjsDestroyDart _destroy;

  static QjsLibrary open({String? libraryPath}) {
    final resolved = libraryPath ?? resolveDefaultPath();
    return QjsLibrary._(DynamicLibrary.open(resolved));
  }

  static String resolveDefaultPath() {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final besideExe = p.join(exeDir, 'irisonic_qjs.dll');
    if (File(besideExe).existsSync()) {
      return besideExe;
    }
    return 'irisonic_qjs.dll';
  }

  String get versionString => _version().toDartString();
}

/// Safe single-isolate wrapper around one sandboxed QuickJS-NG VM instance.
class QjsVm {
  QjsVm({
    QjsLibrary? library,
    int memoryLimitBytes = 64 * 1024 * 1024,
    int stackLimitBytes = 1024 * 1024,
    int timeoutMs = 500,
    QjsHostHandler? onHostCall,
  }) : _lib = library ?? QjsLibrary.open() {
    _hostHandler = onHostCall;
    if (onHostCall != null) {
      _hostCallable = NativeCallable<_IrHostCallbackNative>.isolateLocal(
        _dispatchHostCall,
        exceptionalReturn: -1,
      );
    }

    final cfg = calloc<IrQjsConfig>();
    try {
      cfg.ref
        ..memoryLimitBytes = memoryLimitBytes
        ..stackLimitBytes = stackLimitBytes
        ..timeoutMs = timeoutMs;
      _handle = _lib._create(
        cfg,
        _hostCallable?.nativeFunction ?? nullptr,
        nullptr,
      );
      if (_handle == nullptr) {
        _hostCallable?.close();
        throw const QjsException(
          IrQjsStatus.errOom,
          'Failed to allocate QuickJS-NG VM',
        );
      }
    } finally {
      calloc.free(cfg);
    }
  }

  final QjsLibrary _lib;
  late final Pointer<IrQjsHandle> _handle;
  QjsHostHandler? _hostHandler;
  NativeCallable<_IrHostCallbackNative>? _hostCallable;
  bool _disposed = false;

  String get version => _lib.versionString;
  bool get isDisposed => _disposed;

  int _dispatchHostCall(
    Pointer<Void> hostData,
    IrSlice op,
    IrSlice payload,
    Pointer<IrBuffer> outResult,
  ) {
    final handler = _hostHandler;
    if (handler == null) {
      _writeOutBuffer(outResult, 'No host handler registered');
      return -1;
    }
    try {
      final opStr = _decodeSlice(op);
      final payloadStr = _decodeSlice(payload);
      final response = handler(opStr, payloadStr);
      _writeOutBuffer(outResult, response);
      return 0;
    } catch (error) {
      _writeOutBuffer(outResult, error.toString());
      return -1;
    }
  }

  void _writeOutBuffer(Pointer<IrBuffer> outResult, String value) {
    if (outResult == nullptr) return;
    final bytes = utf8.encode(value);
    if (bytes.isEmpty) {
      outResult.ref
        ..ptr = nullptr
        ..len = 0;
      return;
    }
    final ptr = _lib._alloc(bytes.length);
    if (ptr == nullptr) return;
    ptr.asTypedList(bytes.length).setAll(0, bytes);
    outResult.ref
      ..ptr = ptr
      ..len = bytes.length;
  }

  String eval(String source, {String name = '<eval>'}) {
    _ensureOpen();
    return _withTwoSlices(source, name, (srcSlice, nameSlice) {
      final out = calloc<IrBuffer>();
      try {
        final rc = _lib._eval(_handle, srcSlice, nameSlice, out);
        final text = _takeBuffer(out.ref);
        if (rc != IrQjsStatus.ok) {
          throw QjsException(rc, text);
        }
        return text;
      } finally {
        calloc.free(out);
      }
    });
  }

  String callGlobal(String globalName, {String argsJson = ''}) {
    _ensureOpen();
    return _withTwoSlices(globalName, argsJson, (nameSlice, argsSlice) {
      final out = calloc<IrBuffer>();
      try {
        final rc = _lib._call(_handle, nameSlice, argsSlice, out);
        final text = _takeBuffer(out.ref);
        if (rc != IrQjsStatus.ok) {
          throw QjsException(rc, text);
        }
        return text;
      } finally {
        calloc.free(out);
      }
    });
  }

  /// Executes up to [maxJobs] pending microtasks. Returns true if more remain.
  bool pump({int maxJobs = 64}) {
    _ensureOpen();
    final err = calloc<IrBuffer>();
    try {
      final rc = _lib._pump(_handle, maxJobs, err);
      final msg = _takeBuffer(err.ref);
      if (rc < 0) {
        throw QjsException(rc, msg);
      }
      return rc == IrQjsStatus.moreJobs;
    } finally {
      calloc.free(err);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _lib._destroy(_handle);
    _hostCallable?.close();
    _hostCallable = null;
    _hostHandler = null;
  }

  void _ensureOpen() {
    if (_disposed) {
      throw StateError('QjsVm has been disposed');
    }
  }

  String _takeBuffer(IrBuffer buffer) {
    if (buffer.ptr == nullptr || buffer.len == 0) {
      if (buffer.ptr != nullptr) {
        _lib._free(buffer);
      }
      return '';
    }
    try {
      final bytes = buffer.ptr.asTypedList(buffer.len);
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      _lib._free(buffer);
    }
  }

  static String _decodeSlice(IrSlice slice) {
    if (slice.ptr == nullptr || slice.len == 0) return '';
    return utf8.decode(slice.ptr.asTypedList(slice.len), allowMalformed: true);
  }

  static T _withTwoSlices<T>(
    String a,
    String b,
    T Function(IrSlice aSlice, IrSlice bSlice) fn,
  ) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    final aPtr = aBytes.isEmpty ? nullptr : calloc<Uint8>(aBytes.length);
    final bPtr = bBytes.isEmpty ? nullptr : calloc<Uint8>(bBytes.length);
    final slices = calloc<IrSlice>(2);
    try {
      if (aBytes.isNotEmpty) {
        aPtr.asTypedList(aBytes.length).setAll(0, aBytes);
      }
      if (bBytes.isNotEmpty) {
        bPtr.asTypedList(bBytes.length).setAll(0, bBytes);
      }
      slices[0]
        ..ptr = aPtr
        ..len = aBytes.length;
      slices[1]
        ..ptr = bPtr
        ..len = bBytes.length;
      return fn(slices[0], slices[1]);
    } finally {
      calloc.free(slices);
      if (aPtr != nullptr) calloc.free(aPtr);
      if (bPtr != nullptr) calloc.free(bPtr);
    }
  }
}
