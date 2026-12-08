import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Supported desktop window roles launched by the application entrypoint.
enum WindowRole { primary, miniPlayer, desktopLyrics }

/// Parsed window identity resolved from multi-window JSON or CLI arguments.
@immutable
class WindowLaunchConfig {
  const WindowLaunchConfig({
    this.role = WindowRole.primary,
    this.primaryWindowId,
  });

  final WindowRole role;
  final String? primaryWindowId;
}

/// Parses launch role and primary window target from [windowArguments] or CLI [args].
WindowLaunchConfig parseWindowLaunchConfig({
  String? windowArguments,
  List<String> args = const <String>[],
}) {
  final trimmed = windowArguments?.trim() ?? '';
  if (trimmed.isNotEmpty) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final rawRole = decoded['role'];
        final rawPrimary = decoded['primaryWindowId'];
        if (rawRole is String && rawRole.trim().isNotEmpty) {
          return WindowLaunchConfig(
            role: _roleFromToken(rawRole),
            primaryWindowId: rawPrimary is String && rawPrimary.trim().isNotEmpty
                ? rawPrimary.trim()
                : null,
          );
        }
      }
    } on FormatException {
      // Fall back to CLI arguments when window arguments are non-JSON.
    }
  }
  return WindowLaunchConfig(role: parseWindowRole(args));
}

/// Parses the requested [WindowRole] from CLI startup [args].
WindowRole parseWindowRole(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final arg = args[i].trim();
    if (arg == '--mini-player') return WindowRole.miniPlayer;
    if (arg == '--desktop-lyrics') return WindowRole.desktopLyrics;

    String? rawRole;
    if (arg.startsWith('--role=')) {
      rawRole = arg.substring('--role='.length);
    } else if (arg == '--role' && i + 1 < args.length) {
      rawRole = args[i + 1];
    }

    if (rawRole != null) {
      return _roleFromToken(rawRole);
    }
  }
  return WindowRole.primary;
}

WindowRole _roleFromToken(String token) {
  final normalized = token.trim().toLowerCase().replaceAll(RegExp('[-_]'), '');
  return switch (normalized) {
    'miniplayer' => WindowRole.miniPlayer,
    'desktoplyrics' => WindowRole.desktopLyrics,
    _ => WindowRole.primary,
  };
}

/// Versioned envelope used for multi-window IPC messages.
@immutable
class WindowIpcEnvelope {
  const WindowIpcEnvelope({
    this.v = 1,
    required this.type,
    this.payload = const <String, Object?>{},
  });

  final int v;
  final String type;
  final Map<String, Object?> payload;

  Map<String, Object?> toMap() => <String, Object?>{
    'v': v,
    'type': type,
    'payload': payload,
  };

  factory WindowIpcEnvelope.fromMap(Map<String, Object?> map) {
    final rawType = map['type'];
    if (rawType is! String || rawType.isEmpty) {
      throw const FormatException('WindowIpcEnvelope requires a non-empty type');
    }
    final rawVersion = map['v'];
    final rawPayload = map['payload'];
    final payload = rawPayload is Map
        ? Map<String, Object?>.unmodifiable(
            rawPayload.map((k, val) => MapEntry(k.toString(), val)),
          )
        : const <String, Object?>{};
    return WindowIpcEnvelope(
      v: rawVersion is num ? rawVersion.toInt() : 1,
      type: rawType,
      payload: payload,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WindowIpcEnvelope &&
          v == other.v &&
          type == other.type &&
          mapEquals(payload, other.payload);

  @override
  int get hashCode => Object.hash(
    v,
    type,
    Object.hashAll(payload.entries.map((e) => Object.hash(e.key, e.value))),
  );
}
