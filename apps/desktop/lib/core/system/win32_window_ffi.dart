import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class SingleInstanceMutex {
  SingleInstanceMutex._(this._handle, {required this.isPrimary});

  static const defaultName = r'Local\IrisonicDesktopSingleInstance';
  static const _errorAlreadyExists = 183;

  Pointer<Void> _handle;
  final bool isPrimary;

  /// Keep the primary handle alive until exit. A duplicate closes its handle
  /// immediately so it cannot keep the name reserved after the primary exits.
  static SingleInstanceMutex acquire({String name = defaultName}) {
    if (!Platform.isWindows) {
      return SingleInstanceMutex._(nullptr, isPrimary: true);
    }
    final api = _Win32Kernel.instance;
    final wideName = name.toNativeUtf16();
    try {
      api.setLastError(0);
      final handle = api.createMutex(nullptr, 1, wideName);
      final error = api.getLastError();
      if (handle == nullptr) throw OSError('CreateMutexW failed', error);
      if (error != _errorAlreadyExists) {
        return SingleInstanceMutex._(handle, isPrimary: true);
      }
      if (api.closeHandle(handle) == 0) {
        throw OSError('CloseHandle failed', api.getLastError());
      }
      return SingleInstanceMutex._(nullptr, isPrimary: false);
    } finally {
      malloc.free(wideName);
    }
  }

  void dispose() {
    final handle = _handle;
    if (handle == nullptr) return;
    final api = _Win32Kernel.instance;
    // The isolate may resume on another OS thread. In that case CloseHandle
    // still drops the named object once the final handle is closed.
    final released = api.releaseMutex(handle);
    final releaseError = released == 0 ? api.getLastError() : 0;
    if (api.closeHandle(handle) == 0) {
      throw OSError('CloseHandle failed', api.getLastError());
    }
    _handle = nullptr;
    const errorNotOwner = 288;
    if (released == 0 && releaseError != errorNotOwner) {
      throw OSError('ReleaseMutex failed', releaseError);
    }
  }
}

abstract final class Win32WindowFfi {
  static const primaryWindowClass = 'FLUTTER_RUNNER_WIN32_WINDOW';
  static const primaryWindowTitle = 'Irisonic';
  static const _smRemoteSession = 0x1000;
  static const _swRestore = 9;
  static const _gwlExStyle = -20;
  static const _wsExTransparent = 0x00000020;
  static const _wsExTopmost = 0x00000008;
  static const _lyricsStyles =
      0x00080000 | 0x00000080 | 0x08000000 | _wsExTopmost;
  static const _swpNoSize = 0x0001;
  static const _swpNoMove = 0x0002;
  static const _swpNoZOrder = 0x0004;
  static const _swpNoActivate = 0x0010;
  static const _swpFrameChanged = 0x0020;
  static const _dwmWindowCornerPreference = 33;
  static const _dwmCornerRound = 2;

  /// Returns false if the window is unavailable or Windows denies foreground focus.
  static bool focusExistingPrimary({
    String className = primaryWindowClass,
    String title = primaryWindowTitle,
  }) {
    if (!Platform.isWindows) return false;
    final api = _Win32User.instance;
    return using((arena) {
      final hwnd = api.findWindow(
        className.toNativeUtf16(allocator: arena),
        title.toNativeUtf16(allocator: arena),
      );
      if (hwnd == 0) return false;
      api.showWindow(hwnd, _swRestore);
      return api.setForegroundWindow(hwnd) != 0;
    });
  }

  static bool setLyricsClickThrough(int hwnd, {required bool enabled}) {
    if (!Platform.isWindows || hwnd == 0) return false;
    final api = _Win32User.instance;
    final kernel = _Win32Kernel.instance;
    kernel.setLastError(0);
    final previous = api.getWindowLongPtr(hwnd, _gwlExStyle);
    if (previous == 0 && kernel.getLastError() != 0) return false;
    final styles = previous | _lyricsStyles;
    final updated = enabled
        ? styles | _wsExTransparent
        : styles & ~_wsExTransparent;
    kernel.setLastError(0);
    if (api.setWindowLongPtr(hwnd, _gwlExStyle, updated) == 0 &&
        kernel.getLastError() != 0) {
      return false;
    }
    const keepBounds = _swpNoMove | _swpNoSize | _swpNoActivate;
    if ((previous & _wsExTopmost) == 0 &&
        api.setWindowPos(hwnd, -1, 0, 0, 0, 0, keepBounds) == 0) {
      return false;
    }
    return api.setWindowPos(
          hwnd,
          0,
          0,
          0,
          0,
          0,
          keepBounds | _swpNoZOrder | _swpFrameChanged,
        ) !=
        0;
  }

  /// Probes availability before handing registration to hotkey_manager.
  /// The plugin currently ignores the native registration result on Windows.
  static int? hotkeyRegistrationError(int virtualKey, int modifiers) {
    if (!Platform.isWindows) return null;
    final api = _Win32User.instance;
    final kernel = _Win32Kernel.instance;
    const probeId = 0x4952;
    if (api.registerHotKey(0, probeId, modifiers, virtualKey) == 0) {
      return kernel.getLastError();
    }
    return api.unregisterHotKey(0, probeId) == 0 ? kernel.getLastError() : null;
  }

  /// Returns the HWND of the current thread's active window (or 0 if unavailable).
  static int activeWindowHandle() {
    if (!Platform.isWindows) return 0;
    final api = _Win32User.instance;
    final active = api.getActiveWindow();
    return active != 0 ? active : api.getForegroundWindow();
  }

  /// Returns true when running under Remote Desktop or Microsoft WARP software
  /// Direct3D rasterization, where multi-surface BackdropFilter blurs stall CPU.
  static bool isSoftwareOrRemoteSession() {
    if (!Platform.isWindows) return false;
    try {
      if (_Win32User.instance.getSystemMetrics(_smRemoteSession) != 0) {
        return true;
      }
      return using((arena) {
        final warpName = 'd3d10warp.dll'.toNativeUtf16(allocator: arena);
        return _Win32Kernel.instance.getModuleHandle(warpName) != nullptr;
      });
    } catch (_) {
      return false;
    }
  }

  /// Returns false when the OS or current window does not support rounding.
  static bool setRoundedCorners(int hwnd) {
    if (!Platform.isWindows || hwnd == 0) return false;
    return using((arena) {
      final value = arena<Int32>()..value = _dwmCornerRound;
      return _setWindowAttribute(
            hwnd,
            _dwmWindowCornerPreference,
            value.cast(),
            sizeOf<Int32>(),
          ) ==
          0;
    });
  }

  static final _setWindowAttribute = DynamicLibrary.open('dwmapi.dll')
      .lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
        int Function(int, int, Pointer<Void>, int)
      >('DwmSetWindowAttribute');
}

class _Win32Kernel {
  _Win32Kernel._();
  static final instance = _Win32Kernel._();
  static final _library = DynamicLibrary.open('kernel32.dll');

  final createMutex = _library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Int32, Pointer<Utf16>),
        Pointer<Void> Function(Pointer<Void>, int, Pointer<Utf16>)
      >('CreateMutexW', isLeaf: true);
  final getLastError = _library
      .lookupFunction<Uint32 Function(), int Function()>(
        'GetLastError',
        isLeaf: true,
      );
  final setLastError = _library
      .lookupFunction<Void Function(Uint32), void Function(int)>(
        'SetLastError',
        isLeaf: true,
      );
  final releaseMutex = _library
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('ReleaseMutex', isLeaf: true);
  final closeHandle = _library
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('CloseHandle', isLeaf: true);
  final getModuleHandle = _library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf16>),
        Pointer<Void> Function(Pointer<Utf16>)
      >('GetModuleHandleW', isLeaf: true);
}

class _Win32User {
  _Win32User._();
  static final instance = _Win32User._();
  static final _library = DynamicLibrary.open('user32.dll');

  final getSystemMetrics = _library
      .lookupFunction<Int32 Function(Int32), int Function(int)>(
        'GetSystemMetrics',
        isLeaf: true,
      );

  final findWindow = _library
      .lookupFunction<
        IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
        int Function(Pointer<Utf16>, Pointer<Utf16>)
      >('FindWindowW');
  final showWindow = _library
      .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
        'ShowWindow',
      );
  final setForegroundWindow = _library
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'SetForegroundWindow',
      );
  final getWindowLongPtr = _library
      .lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>(
        'GetWindowLongPtrW',
        isLeaf: true,
      );
  final setWindowLongPtr = _library
      .lookupFunction<
        IntPtr Function(IntPtr, Int32, IntPtr),
        int Function(int, int, int)
      >('SetWindowLongPtrW', isLeaf: true);
  final registerHotKey = _library
      .lookupFunction<
        Int32 Function(IntPtr, Int32, Uint32, Uint32),
        int Function(int, int, int, int)
      >('RegisterHotKey', isLeaf: true);
  final unregisterHotKey = _library
      .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
        'UnregisterHotKey',
        isLeaf: true,
      );
  final setWindowPos = _library
      .lookupFunction<
        Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
        int Function(int, int, int, int, int, int, int)
      >('SetWindowPos');
  final getActiveWindow = _library
      .lookupFunction<IntPtr Function(), int Function()>(
        'GetActiveWindow',
        isLeaf: true,
      );
  final getForegroundWindow = _library
      .lookupFunction<IntPtr Function(), int Function()>(
        'GetForegroundWindow',
        isLeaf: true,
      );
}
