import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/catalog_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../lyrics/timed_lyric_painter.dart';
import '../mini_player/floating_window_models.dart';

/// Borderless transparent click-through desktop lyrics window (spec §5.1).
class DesktopLyricsWindow extends StatefulWidget {
  const DesktopLyricsWindow({
    super.key,
    required this.viewModel,
    this.actions = const FloatingWindowActions(),
    this.initialStyle,
    this.initialPreset = DesktopLyricsPreset.appleWhite,
    this.initialLocked = false,
    this.positionListenable,
    this.onStyleChanged,
    this.onLockedChanged,
    this.glassTier = LiquidGlassRenderTier.full,
  });

  static const Key toolbarKey = ValueKey<String>('desktop_lyrics_toolbar');
  static const Key unlockHotspotKey = ValueKey<String>('desktop_lyrics_unlock_hotspot');
  static const Key fontDecreaseKey = ValueKey<String>('desktop_lyrics_font_decrease');
  static const Key fontIncreaseKey = ValueKey<String>('desktop_lyrics_font_increase');
  static const Key presetCycleKey = ValueKey<String>('desktop_lyrics_preset_cycle');
  static const Key alignCycleKey = ValueKey<String>('desktop_lyrics_align_cycle');
  static const Key layoutCycleKey = ValueKey<String>('desktop_lyrics_layout_cycle');
  static const Key lockToggleKey = ValueKey<String>('desktop_lyrics_lock_toggle');

  final FloatingPlaybackViewModel viewModel;
  final FloatingWindowActions actions;
  final DesktopLyricsStyle? initialStyle;
  final DesktopLyricsPreset initialPreset;
  final bool initialLocked;
  final ValueListenable<int>? positionListenable;
  final ValueChanged<DesktopLyricsStyle>? onStyleChanged;
  final ValueChanged<bool>? onLockedChanged;
  final LiquidGlassRenderTier glassTier;

  @override
  State<DesktopLyricsWindow> createState() => _DesktopLyricsWindowState();
}

class _DesktopLyricsWindowState extends State<DesktopLyricsWindow> {
  static const double _fontStep = 2.0;

  late final ValueNotifier<int> _internalPosition;
  late DesktopLyricsPreset _preset;
  late DesktopLyricsStyle _style;
  late bool _isLocked;
  bool _hovered = false;
  bool _hotspotHovered = false;
  int _activeLineIndex = -1;

  ValueListenable<int> get _effectivePosition => widget.positionListenable ?? _internalPosition;

  @override
  void initState() {
    super.initState();
    _internalPosition = ValueNotifier<int>(widget.viewModel.positionMs);
    _preset = widget.initialPreset;
    _style = widget.initialStyle ?? DesktopLyricsStyle.fromPreset(_preset);
    _isLocked = widget.initialLocked;
    _activeLineIndex = _resolveActiveIndex(_effectivePosition.value);
    _effectivePosition.addListener(_onPositionTick);
  }

  @override
  void didUpdateWidget(DesktopLyricsWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      (oldWidget.positionListenable ?? _internalPosition).removeListener(_onPositionTick);
      _effectivePosition.addListener(_onPositionTick);
    }
    if (oldWidget.viewModel.positionMs != widget.viewModel.positionMs) {
      _internalPosition.value = widget.viewModel.positionMs;
    }
    _activeLineIndex = _resolveActiveIndex(_effectivePosition.value);
  }

  @override
  void dispose() {
    _effectivePosition.removeListener(_onPositionTick);
    _internalPosition.dispose();
    super.dispose();
  }

  int _resolveActiveIndex(int positionMs) {
    final timeline = widget.viewModel.timeline;
    if (timeline.isEmpty) return -1;
    final idx = timeline.lineIndexAt(positionMs);
    return idx < 0 ? 0 : idx;
  }

  void _onPositionTick() {
    final nextIndex = _resolveActiveIndex(_effectivePosition.value);
    if (nextIndex == _activeLineIndex) return;
    setState(() => _activeLineIndex = nextIndex);
  }

  void _updateStyle(DesktopLyricsStyle next) {
    if (next == _style) return;
    setState(() => _style = next);
    widget.onStyleChanged?.call(next);
  }

  void _adjustFontSize(double delta) => _updateStyle(_style.copyWith(fontSize: _style.fontSize + delta));

  void _cyclePreset() {
    _preset = _preset.next;
    _updateStyle(_style.applyPreset(_preset));
  }

  void _cycleAlignment() {
    final next = switch (_style.textAlign) {
      TextAlign.left || TextAlign.start => TextAlign.center,
      TextAlign.center => TextAlign.right,
      _ => TextAlign.left,
    };
    _updateStyle(_style.copyWith(textAlign: next));
  }

  void _cycleLayout() => _updateStyle(_style.copyWith(layout: _style.layout.next));

  void _setLocked(bool locked) {
    if (_isLocked == locked) return;
    setState(() {
      _isLocked = locked;
      if (locked) _hovered = false;
    });
    widget.actions.onToggleClickThrough?.call(locked);
    widget.onLockedChanged?.call(locked);
  }

  void _setHovered(bool value) {
    if (_isLocked || _hovered == value) return;
    setState(() => _hovered = value);
  }

  @override
  Widget build(BuildContext context) {
    final showChrome = !_isLocked && _hovered;
    return Material(
      type: MaterialType.transparency,
      child: MouseRegion(
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(child: _buildLyricBody(showChrome)),
            if (showChrome)
              Positioned(
                top: 4,
                left: 8,
                right: 8,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _buildToolbar(context),
                ),
              ),
            if (_isLocked) Positioned(top: 4, right: 4, child: _buildUnlockHotspot()),
          ],
        ),
      ),
    );
  }

  Widget _buildLyricBody(bool showFrame) {
    final decoration = showFrame
        ? BoxDecoration(
            color: const Color(0x2E141416),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x40FFFFFF), width: 0.75),
          )
        : const BoxDecoration(color: Colors.transparent);

    final stage = RepaintBoundary(
      child: AnimatedContainer(
        duration: LiquidMotion.fast,
        decoration: decoration,
        padding: const EdgeInsets.fromLTRB(16, 42, 16, 10),
        alignment: _alignmentFor(_style.textAlign),
        child: LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: _alignmentFor(_style.textAlign),
            child: SizedBox(
              width: constraints.maxWidth.isFinite ? constraints.maxWidth : 600,
              child: _buildLinesByLayout(),
            ),
          ),
        ),
      ),
    );
    if (_isLocked) return stage;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => widget.actions.onStartWindowDrag?.call(),
      child: stage,
    );
  }

  Widget _buildLinesByLayout() {
    final lines = widget.viewModel.timeline.lines;
    if (lines.isEmpty || _activeLineIndex < 0) {
      final fallback = '${widget.viewModel.displayTitle} — ${widget.viewModel.displayArtist}';
      return _OutlinedTimedLyricLine(
        line: LyricLine(timeMs: 0, text: fallback),
        style: _style,
        positionListenable: _effectivePosition,
        active: true,
      );
    }

    final current = lines[_activeLineIndex.clamp(0, lines.length - 1)];
    return switch (_style.layout) {
      DesktopLyricsLayout.singleLine => _OutlinedTimedLyricLine(
        line: current,
        style: _style,
        positionListenable: _effectivePosition,
        active: true,
      ),
      DesktopLyricsLayout.mainWithTranslation => _buildMainWithTranslation(current),
      DesktopLyricsLayout.dualAlternating => _buildDualAlternating(lines),
    };
  }

  Widget _buildMainWithTranslation(LyricLine current) {
    final secondary = _resolveSecondaryText(current);
    final subFontSize = (_style.fontSize * 0.56).clamp(13.0, 26.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: _crossAxisFor(_style.textAlign),
      children: <Widget>[
        _OutlinedTimedLyricLine(line: current, style: _style, positionListenable: _effectivePosition, active: true),
        if (secondary != null) ...<Widget>[
          const SizedBox(height: 6),
          _buildOutlinedSubLine(secondary, subFontSize),
        ],
      ],
    );
  }

  Widget _buildOutlinedSubLine(String text, double fontSize) {
    final baseStyle = LiquidTypography.lyricDocked.copyWith(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.25);
    return Stack(
      children: <Widget>[
        _OutlinedTimedLyricLine.strokeLayer(
          text: text,
          textStyle: baseStyle,
          strokeColor: _style.strokeColor,
          strokeWidth: (fontSize * 0.12).clamp(1.8, 3.2),
          textAlign: _style.textAlign,
          blurRadius: 8,
          maxLines: 1,
        ),
        SizedBox(
          width: double.infinity,
          child: Text(text, textAlign: _style.textAlign, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle.copyWith(color: _style.upcomingColor)),
        ),
      ],
    );
  }

  Widget _buildDualAlternating(List<LyricLine> lines) {
    final idx = _activeLineIndex.clamp(0, lines.length - 1);
    final current = lines[idx];
    final next = idx + 1 < lines.length ? lines[idx + 1] : null;
    final currentOnTop = idx.isEven;
    final secondaryStyle = _style.copyWith(fontSize: _style.fontSize * 0.84);
    final topLine = currentOnTop ? current : next;
    final bottomLine = currentOnTop ? next : current;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: _crossAxisFor(_style.textAlign),
      children: <Widget>[
        if (topLine != null)
          _OutlinedTimedLyricLine(line: topLine, style: currentOnTop ? _style : secondaryStyle, positionListenable: _effectivePosition, active: currentOnTop),
        if (bottomLine != null) ...<Widget>[
          const SizedBox(height: 6),
          _OutlinedTimedLyricLine(line: bottomLine, style: currentOnTop ? secondaryStyle : _style, positionListenable: _effectivePosition, active: !currentOnTop),
        ],
      ],
    );
  }

  Widget _buildUnlockHotspot() {
    return Tooltip(
      message: '解锁桌面歌词',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hotspotHovered = true),
        onExit: (_) => setState(() => _hotspotHovered = false),
        child: GestureDetector(
          key: DesktopLyricsWindow.unlockHotspotKey,
          behavior: HitTestBehavior.opaque,
          onTap: () => _setLocked(false),
          child: AnimatedContainer(
            duration: LiquidMotion.fast,
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: _hotspotHovered ? const Color(0x88141416) : const Color(0x24141416),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.lock_rounded, size: 13, color: Colors.white.withValues(alpha: _hotspotHovered ? 0.92 : 0.35)),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    final colors = LiquidColors.of(context);
    final playing = widget.viewModel.isPlaying;
    final alignIcon = switch (_style.textAlign) {
      TextAlign.left || TextAlign.start => Icons.format_align_left_rounded,
      TextAlign.right || TextAlign.end => Icons.format_align_right_rounded,
      _ => Icons.format_align_center_rounded,
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: LiquidGlassSurface(
        key: DesktopLyricsWindow.toolbarKey,
        borderRadius: BorderRadius.circular(999),
        tier: widget.glassTier,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LiquidIconButton(icon: Icons.skip_previous_rounded, tooltip: '上一首', size: 26, iconSize: 16, onPressed: widget.actions.onPrevious),
            LiquidIconButton(icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: playing ? '暂停' : '播放', size: 28, iconSize: 18, active: playing, onPressed: widget.actions.onTogglePlayPause),
            LiquidIconButton(icon: Icons.skip_next_rounded, tooltip: '下一首', size: 26, iconSize: 16, onPressed: widget.actions.onNext),
            _toolbarDivider(colors.separator),
            LiquidIconButton(key: DesktopLyricsWindow.lockToggleKey, icon: Icons.lock_outline_rounded, tooltip: '锁定桌面歌词', size: 26, iconSize: 15, onPressed: () => _setLocked(true)),
            _toolbarChip(DesktopLyricsWindow.fontDecreaseKey, 'A-', '减小字号', colors, () => _adjustFontSize(-_fontStep)),
            _toolbarChip(DesktopLyricsWindow.fontIncreaseKey, 'A+', '增大字号', colors, () => _adjustFontSize(_fontStep)),
            _toolbarPresetDot(colors),
            LiquidIconButton(key: DesktopLyricsWindow.alignCycleKey, icon: alignIcon, tooltip: '切换对齐', size: 26, iconSize: 15, onPressed: _cycleAlignment),
            _toolbarChip(DesktopLyricsWindow.layoutCycleKey, _style.layout.label, '切换单/双行', colors, _cycleLayout),
            _toolbarDivider(colors.separator),
            LiquidIconButton(icon: Icons.close_rounded, tooltip: '关闭桌面歌词', size: 26, iconSize: 15, onPressed: widget.actions.onCloseWindow),
          ],
        ),
      ),
    );
  }

  Widget _toolbarPresetDot(LiquidColors colors) => Tooltip(
    message: '切换配色：${_preset.label}',
    child: GestureDetector(
      key: DesktopLyricsWindow.presetCycleKey,
      behavior: HitTestBehavior.opaque,
      onTap: _cyclePreset,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(color: _preset.sungColor, shape: BoxShape.circle, border: Border.all(color: colors.labelPrimary, width: 1)),
        ),
      ),
    ),
  );

  Widget _toolbarChip(Key key, String label, String tooltip, LiquidColors colors, VoidCallback onTap) => Tooltip(
    message: tooltip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(label, style: LiquidTypography.caption.copyWith(color: colors.labelPrimary, fontWeight: FontWeight.w700)),
        ),
      ),
    ),
  );

  static Widget _toolbarDivider(Color color) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: SizedBox(width: 1, height: 14, child: ColoredBox(color: color)),
  );

  static String? _resolveSecondaryText(LyricLine line) {
    final tr = line.translation?.trim();
    if (tr != null && tr.isNotEmpty) return tr;
    final rm = line.romaji?.trim();
    return (rm != null && rm.isNotEmpty) ? rm : null;
  }

  static Alignment _alignmentFor(TextAlign align) => switch (align) {
    TextAlign.left || TextAlign.start => Alignment.centerLeft,
    TextAlign.right || TextAlign.end => Alignment.centerRight,
    _ => Alignment.center,
  };

  static CrossAxisAlignment _crossAxisFor(TextAlign align) => switch (align) {
    TextAlign.left || TextAlign.start => CrossAxisAlignment.start,
    TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
    _ => CrossAxisAlignment.center,
  };
}

class _OutlinedTimedLyricLine extends StatelessWidget {
  const _OutlinedTimedLyricLine({required this.line, required this.style, required this.positionListenable, required this.active});

  final LyricLine line;
  final DesktopLyricsStyle style;
  final ValueListenable<int> positionListenable;
  final bool active;

  static Widget strokeLayer({
    required String text,
    required TextStyle textStyle,
    required Color strokeColor,
    required double strokeWidth,
    required TextAlign textAlign,
    required double blurRadius,
    int? maxLines,
  }) {
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = StrokeJoin.round
      ..color = strokeColor;
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: textStyle.copyWith(
            foreground: strokePaint,
            shadows: <Shadow>[Shadow(color: strokeColor, blurRadius: blurRadius, offset: const Offset(0, 2))],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = LiquidTypography.lyricDesktop.copyWith(fontSize: style.fontSize, fontWeight: style.fontWeight, height: 1.22);
    return RepaintBoundary(
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          strokeLayer(text: line.text, textStyle: textStyle, strokeColor: style.strokeColor, strokeWidth: (style.fontSize * 0.11).clamp(2.2, 4.4), textAlign: style.textAlign, blurRadius: 10),
          SizedBox(
            width: double.infinity,
            child: TimedLyricText(
              line: line,
              style: textStyle,
              upcomingColor: style.upcomingColor,
              sungColor: style.sungColor,
              positionListenable: positionListenable,
              active: active,
              enableGlow: active,
              textAlign: style.textAlign,
            ),
          ),
        ],
      ),
    );
  }
}
