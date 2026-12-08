import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Descriptor for a single keyboard shortcut entry displayed in Settings §5.2.
@immutable
class DesktopShortcutEntry {
  const DesktopShortcutEntry({
    required this.keys,
    required this.description,
  });

  final List<String> keys;
  final String description;
}

/// Canonical 14 desktop shortcuts defined in DESKTOP_APPLE_MUSIC_SPEC §5.2.
const List<DesktopShortcutEntry> kDesktopShortcutEntries =
    <DesktopShortcutEntry>[
      DesktopShortcutEntry(
        keys: <String>['Space'],
        description: '播放/暂停（输入框自动放行）',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'I'],
        description: '曲目详情（标签/码率/路径）',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'Shift', 'F'],
        description: '真全屏沉浸播放切换',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'Shift', 'R'],
        description: '在资源管理器中显示文件',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'Shift', 'M'],
        description: '悬浮 MiniPlayer 切换',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', ','],
        description: '打开设置弹窗',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'Alt', 'U'],
        description: '停靠/桌面歌词显隐',
      ),
      DesktopShortcutEntry(
        keys: <String>['Delete'],
        description: '从队列/歌单/下载移除（需确认）',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'Alt', 'E'],
        description: '均衡器与音效浮层',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', '← / →'],
        description: '上一首/下一首（Shift ±10s）',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'L'],
        description: '定位滚动至当前播放曲目',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', '↑ / ↓', 'M'],
        description: '音量 ±5% / 静音',
      ),
      DesktopShortcutEntry(
        keys: <String>['Ctrl', 'F'],
        description: '聚焦搜索或页内过滤框',
      ),
      DesktopShortcutEntry(
        keys: <String>['Alt', '← / →', 'Esc'],
        description: '历史后退前进 / 关闭浮层与全屏',
      ),
    ];

/// Callback bundle handling all 14 desktop shortcuts from spec §5.2.
@immutable
class DesktopShortcutHandlers {
  const DesktopShortcutHandlers({
    this.onTogglePlayPause,
    this.onToggleFullscreen,
    this.onToggleMiniPlayer,
    this.onToggleDesktopLyrics,
    this.onToggleAudioFx,
    this.onLocateCurrentTrack,
    this.onFocusSearch,
    this.onShowTrackInfo,
    this.onRevealInExplorer,
    this.onOpenSettings,
    this.onRemoveSelected,
    this.onPreviousTrack,
    this.onNextTrack,
    this.onSeekBackward,
    this.onSeekForward,
    this.onVolumeUp,
    this.onVolumeDown,
    this.onToggleMute,
    this.onNavigateBack,
    this.onNavigateForward,
    this.onDismissOverlay,
  });

  final VoidCallback? onTogglePlayPause;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onToggleMiniPlayer;
  final VoidCallback? onToggleDesktopLyrics;
  final VoidCallback? onToggleAudioFx;
  final VoidCallback? onLocateCurrentTrack;
  final VoidCallback? onFocusSearch;
  final VoidCallback? onShowTrackInfo;
  final VoidCallback? onRevealInExplorer;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onRemoveSelected;
  final VoidCallback? onPreviousTrack;
  final VoidCallback? onNextTrack;
  final VoidCallback? onSeekBackward;
  final VoidCallback? onSeekForward;
  final VoidCallback? onVolumeUp;
  final VoidCallback? onVolumeDown;
  final VoidCallback? onToggleMute;
  final VoidCallback? onNavigateBack;
  final VoidCallback? onNavigateForward;
  final VoidCallback? onDismissOverlay;
}

/// Returns true when the current primary focus belongs to an [EditableText].
bool isEditableTextFocused([FocusNode? focusNode]) {
  final target = focusNode ?? FocusManager.instance.primaryFocus;
  final ctx = target?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Root keyboard shortcut scope dispatching all 14 spec §5.2 desktop shortcuts.
///
/// Unmodified `Space`, `M`, and `Delete` keys automatically pass through when
/// an [EditableText] currently owns primary focus.
class DesktopShortcutsScope extends StatelessWidget {
  const DesktopShortcutsScope({
    super.key,
    required this.handlers,
    required this.child,
    this.focusNode,
    this.autofocus = true,
    this.enabled = true,
  });

  final DesktopShortcutHandlers handlers;
  final Widget child;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      onKeyEvent: _handleKeyEvent,
      child: child,
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!enabled) return KeyEventResult.ignored;
    final isDown = event is KeyDownEvent;
    final isRepeat = event is KeyRepeatEvent;
    if (!isDown && !isRepeat) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed;
    final shift = keyboard.isShiftPressed;
    final alt = keyboard.isAltPressed;
    final meta = keyboard.isMetaPressed;
    if (meta) return KeyEventResult.ignored;

    final action = _resolveAction(
      key: key,
      ctrl: ctrl,
      shift: shift,
      alt: alt,
      isRepeat: isRepeat,
    );
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  VoidCallback? _resolveAction({
    required LogicalKeyboardKey key,
    required bool ctrl,
    required bool shift,
    required bool alt,
    required bool isRepeat,
  }) {
    if (!ctrl && !shift && !alt) {
      return _resolveUnmodified(key, isRepeat: isRepeat);
    }
    if (ctrl && !shift && !alt) {
      return _resolveCtrlOnly(key, isRepeat: isRepeat);
    }
    if (ctrl && shift && !alt) {
      return _resolveCtrlShift(key, isRepeat: isRepeat);
    }
    if (ctrl && !shift && alt) {
      return _resolveCtrlAlt(key, isRepeat: isRepeat);
    }
    if (!ctrl && !shift && alt && !isRepeat) {
      return _resolveAltOnly(key);
    }
    return null;
  }

  VoidCallback? _resolveUnmodified(
    LogicalKeyboardKey key, {
    required bool isRepeat,
  }) {
    if (isRepeat) return null;
    if (key == LogicalKeyboardKey.escape) return handlers.onDismissOverlay;
    if (isEditableTextFocused()) return null;

    if (key == LogicalKeyboardKey.space) return handlers.onTogglePlayPause;
    if (key == LogicalKeyboardKey.keyM) return handlers.onToggleMute;
    if (key == LogicalKeyboardKey.delete) return handlers.onRemoveSelected;
    return null;
  }

  VoidCallback? _resolveCtrlOnly(
    LogicalKeyboardKey key, {
    required bool isRepeat,
  }) {
    if (key == LogicalKeyboardKey.arrowUp) return handlers.onVolumeUp;
    if (key == LogicalKeyboardKey.arrowDown) return handlers.onVolumeDown;
    if (isRepeat) return null;

    if (key == LogicalKeyboardKey.comma) return handlers.onOpenSettings;
    if (key == LogicalKeyboardKey.keyL) return handlers.onLocateCurrentTrack;
    if (key == LogicalKeyboardKey.keyF) return handlers.onFocusSearch;
    if (key == LogicalKeyboardKey.keyI) return handlers.onShowTrackInfo;
    if (key == LogicalKeyboardKey.arrowLeft) return handlers.onPreviousTrack;
    if (key == LogicalKeyboardKey.arrowRight) return handlers.onNextTrack;
    return null;
  }

  VoidCallback? _resolveCtrlShift(
    LogicalKeyboardKey key, {
    required bool isRepeat,
  }) {
    if (key == LogicalKeyboardKey.arrowLeft) return handlers.onSeekBackward;
    if (key == LogicalKeyboardKey.arrowRight) return handlers.onSeekForward;
    if (isRepeat) return null;

    if (key == LogicalKeyboardKey.keyF) return handlers.onToggleFullscreen;
    if (key == LogicalKeyboardKey.keyM) return handlers.onToggleMiniPlayer;
    if (key == LogicalKeyboardKey.keyR) return handlers.onRevealInExplorer;
    return null;
  }

  VoidCallback? _resolveCtrlAlt(
    LogicalKeyboardKey key, {
    required bool isRepeat,
  }) {
    if (isRepeat) return null;
    if (key == LogicalKeyboardKey.keyU) return handlers.onToggleDesktopLyrics;
    if (key == LogicalKeyboardKey.keyE) return handlers.onToggleAudioFx;
    return null;
  }

  VoidCallback? _resolveAltOnly(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowLeft) return handlers.onNavigateBack;
    if (key == LogicalKeyboardKey.arrowRight) return handlers.onNavigateForward;
    return null;
  }
}
