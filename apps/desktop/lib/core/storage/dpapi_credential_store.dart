import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

abstract interface class DpapiCipher {
  Uint8List protect(Uint8List bytes, {Uint8List? entropy});
  Uint8List unprotect(Uint8List bytes, {Uint8List? entropy});
}

final class DpapiException implements Exception {
  const DpapiException(this.operation, this.code);

  final String operation;
  final int code;

  @override
  String toString() => '$operation failed (Win32 error $code)';
}

final class _DataBlob extends Struct {
  @Uint32()
  external int length;

  external Pointer<Uint8> data;
}

typedef _CryptProtectNative = Int32 Function(
  Pointer<_DataBlob>,
  Pointer<Utf16>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_DataBlob>,
);
typedef _CryptUnprotectNative = Int32 Function(
  Pointer<_DataBlob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_DataBlob>,
);
typedef _CryptProtect = int Function(
  Pointer<_DataBlob>,
  Pointer<Utf16>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_DataBlob>,
);
typedef _CryptUnprotect = int Function(
  Pointer<_DataBlob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_DataBlob>,
);

/// Windows current-user protection with UI disabled.
final class WindowsDpapiCipher implements DpapiCipher {
  WindowsDpapiCipher() {
    if (!Platform.isWindows) throw UnsupportedError('DPAPI requires Windows');
  }

  static const _uiForbidden = 0x1;
  late final _crypt32 = DynamicLibrary.open('crypt32.dll');
  late final _kernel32 = DynamicLibrary.open('kernel32.dll');
  late final _protect = _crypt32
      .lookupFunction<_CryptProtectNative, _CryptProtect>('CryptProtectData');
  late final _unprotect = _crypt32
      .lookupFunction<_CryptUnprotectNative, _CryptUnprotect>(
        'CryptUnprotectData',
      );
  late final _localFree = _kernel32
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('LocalFree');
  late final _lastError = _kernel32
      .lookupFunction<Uint32 Function(), int Function()>('GetLastError');

  @override
  Uint8List protect(Uint8List bytes, {Uint8List? entropy}) =>
      _transform(bytes, entropy, decrypt: false);

  @override
  Uint8List unprotect(Uint8List bytes, {Uint8List? entropy}) =>
      _transform(bytes, entropy, decrypt: true);

  Uint8List _transform(
    Uint8List bytes,
    Uint8List? entropy, {
    required bool decrypt,
  }) => using((arena) {
    final input = _allocateBlob(arena, bytes);
    final bound = entropy == null ? nullptr : _allocateBlob(arena, entropy);
    final output = arena<_DataBlob>();
    final lastError = _lastError;
    final localFree = _localFree;
    try {
      final result = decrypt
          ? _unprotect(
              input,
              nullptr,
              bound,
              nullptr,
              nullptr,
              _uiForbidden,
              output,
            )
          : _protect(
              input,
              nullptr,
              bound,
              nullptr,
              nullptr,
              _uiForbidden,
              output,
            );
      if (result == 0) {
        throw DpapiException(
          decrypt ? 'CryptUnprotectData' : 'CryptProtectData',
          lastError(),
        );
      }
      if (output.ref.length == 0) return Uint8List(0);
      return Uint8List.fromList(output.ref.data.asTypedList(output.ref.length));
    } finally {
      _clearBlob(input);
      if (output.ref.data != nullptr) {
        _clearBlob(output);
        localFree(output.ref.data.cast());
      }
    }
  });

  Pointer<_DataBlob> _allocateBlob(Arena arena, Uint8List bytes) {
    final blob = arena<_DataBlob>();
    blob.ref.length = bytes.length;
    blob.ref.data = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    blob.ref.data.asTypedList(bytes.length).setAll(0, bytes);
    return blob;
  }

  void _clearBlob(Pointer<_DataBlob> blob) => blob.ref.data
      .asTypedList(blob.ref.length)
      .fillRange(0, blob.ref.length, 0);
}

/// Stores only endpoint keys and DPAPI ciphertext in a dedicated JSON file.
/// Access this file from one owning isolate.
final class DpapiCredentialStore {
  DpapiCredentialStore(this._file, {DpapiCipher? cipher})
    : _cipher = cipher ?? WindowsDpapiCipher();

  final File _file;
  final DpapiCipher _cipher;

  static String endpointKey(String baseUrl, String serverId) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.hasAuthority) {
      throw ArgumentError(
        'Expected an HTTP(S) base URL without credentials, query or fragment',
      );
    }
    final id = serverId.trim();
    if (id.isEmpty) throw ArgumentError('Server ID cannot be blank');
    final path = uri.normalizePath().path.replaceFirst(RegExp(r'/+$'), '');
    return uri
        .replace(path: '$path/id', fragment: Uri.encodeComponent(id))
        .toString();
  }

  String? read(String baseUrl, String serverId) {
    final key = endpointKey(baseUrl, serverId);
    final encoded = _readEntries()[key];
    if (encoded == null) return null;
    final plaintext = _cipher.unprotect(
      base64Decode(encoded),
      entropy: _utf8Bytes(key),
    );
    try {
      return utf8.decode(plaintext);
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }

  void write(String baseUrl, String serverId, String credential) {
    final key = endpointKey(baseUrl, serverId);
    final entries = _readEntries();
    final plaintext = _utf8Bytes(credential);
    try {
      entries[key] = base64Encode(
        _cipher.protect(plaintext, entropy: _utf8Bytes(key)),
      );
      _writeEntries(entries);
    } finally {
      plaintext.fillRange(0, plaintext.length, 0);
    }
  }

  void delete(String baseUrl, String serverId) {
    final key = endpointKey(baseUrl, serverId);
    final entries = _readEntries();
    if (entries.remove(key) != null) _writeEntries(entries);
  }

  Map<String, String> _readEntries() {
    if (!_file.existsSync()) return {};
    final decoded = jsonDecode(_file.readAsStringSync());
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid credential file');
    }
    final entries = <String, String>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (value is! String) {
        throw const FormatException('Invalid credential blob');
      }
      entries[entry.key] = value;
    }
    return entries;
  }

  void _writeEntries(Map<String, String> entries) {
    final parent = _file.absolute.parent..createSync(recursive: true);
    final temp = parent.createTempSync('.credentials-');
    try {
      final staged = File(p.join(temp.path, 'encrypted.json'));
      staged.writeAsStringSync(jsonEncode(entries), flush: true);
      staged.renameSync(_file.absolute.path);
    } finally {
      temp.deleteSync(recursive: true);
    }
  }
}

Uint8List _utf8Bytes(String value) => utf8.encode(value);
