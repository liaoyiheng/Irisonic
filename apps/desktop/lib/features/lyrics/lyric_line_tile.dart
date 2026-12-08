import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/catalog_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'timed_lyric_painter.dart';

/// Visual styling mode for lyric rendering.
enum LyricsDisplayMode { docked, immersive }

/// Single lyric line row with distance-based depth-of-field, hover clarity,
/// translation/romanization sub-lines, and sharp active-line sweep.
class LyricLineTile extends StatefulWidget {
  const LyricLineTile({
    super.key,
    required this.index,
    required this.line,
    required this.fontSize,
    required this.mode,
    required this.isPlaying,
    required this.showTranslation,
    required this.showRomanization,
    required this.activeIndexListenable,
    required this.browsingListenable,
    required this.positionListenable,
    required this.onTap,
    this.isCredit = false,
  });

  final int index;
  final LyricLine line;
  final double fontSize;
  final LyricsDisplayMode mode;
  final bool isPlaying;
  final bool showTranslation;
  final bool showRomanization;
  final ValueListenable<int> activeIndexListenable;
  final ValueListenable<bool> browsingListenable;
  final ValueListenable<int> positionListenable;
  final VoidCallback onTap;
  final bool isCredit;

  @override
  State<LyricLineTile> createState() => _LyricLineTileState();
}

class _LyricLineTileState extends State<LyricLineTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge(<Listenable>[
      widget.activeIndexListenable,
      widget.browsingListenable,
    ]);

    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) => _buildContent(context),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final activeIndex = widget.activeIndexListenable.value;
    final browsing = widget.browsingListenable.value;
    final distance = activeIndex < 0 ? 1 : widget.index - activeIndex;
    final isActive = distance == 0;
    final colors = LiquidColors.of(context);
    final isLightDocked =
        widget.mode == LyricsDisplayMode.docked && !colors.isDark;

    final metrics = _resolveDepthMetrics(
      distance: distance,
      isPlaying: widget.isPlaying,
      browsing: browsing || _hovered,
    );

    final mainStyle = _buildMainStyle(isLightDocked, colors);
    final subStyle = _buildSubStyle(isLightDocked, colors, isActive);
    final upcomingColor = isLightDocked
        ? const Color(0xFF6E6E73)
        : Colors.white.withValues(alpha: 0.40);
    final sungColor = isLightDocked ? Colors.black : Colors.white;

    final rowBody = _buildRowBody(
      context: context,
      isActive: isActive,
      isLightDocked: isLightDocked,
      colors: colors,
      mainStyle: mainStyle,
      subStyle: subStyle,
      upcomingColor: upcomingColor,
      sungColor: sungColor,
    );

    final scaled = AnimatedScale(
      scale: (isActive && !widget.isCredit) ? 1.025 : 1.0,
      alignment: Alignment.centerLeft,
      duration: LiquidMotion.fast,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: metrics.alpha,
        duration: const Duration(milliseconds: 180),
        child: rowBody,
      ),
    );

    final isMatte =
        LiquidGlassTierScope.maybeOf(context) == LiquidGlassRenderTier.matte;
    final shouldBlur =
        !isMatte && !isActive && metrics.blur > 0.05 && distance.abs() <= 15;
    if (!shouldBlur) return scaled;

    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: metrics.blur,
        sigmaY: metrics.blur,
      ),
      child: scaled,
    );
  }

  Widget _buildRowBody({
    required BuildContext context,
    required bool isActive,
    required bool isLightDocked,
    required LiquidColors colors,
    required TextStyle mainStyle,
    required TextStyle subStyle,
    required Color upcomingColor,
    required Color sungColor,
  }) {
    final hoverColor = _hovered
        ? (isLightDocked
              ? colors.labelPrimary.withValues(alpha: 0.06)
              : Colors.white.withValues(alpha: 0.08))
        : Colors.transparent;
    final verticalPad = widget.isCredit ? 5.0 : 9.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: verticalPad),
          decoration: BoxDecoration(
            color: hoverColor,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TimedLyricText(
                line: widget.line,
                style: mainStyle,
                upcomingColor: upcomingColor,
                sungColor: sungColor,
                positionListenable: widget.positionListenable,
                active: isActive,
                enableGlow: !widget.isCredit && !isLightDocked,
              ),
              if (widget.showRomanization &&
                  (widget.line.romaji ?? '').trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(widget.line.romaji!, style: subStyle),
              ],
              if (widget.showTranslation &&
                  (widget.line.translation ?? '').trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 3),
                Text(widget.line.translation!, style: subStyle),
              ],
            ],
          ),
        ),
      ),
    );
  }

  TextStyle _buildMainStyle(bool isLightDocked, LiquidColors colors) {
    if (widget.isCredit) {
      return LiquidTypography.bodyMedium.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: isLightDocked
            ? colors.labelSecondary
            : Colors.white.withValues(alpha: 0.65),
      );
    }
    return LiquidTypography.lyricDesktop.copyWith(
      fontSize: widget.fontSize,
      fontWeight: widget.mode == LyricsDisplayMode.immersive
          ? FontWeight.w800
          : FontWeight.w700,
      height: widget.mode == LyricsDisplayMode.immersive ? 1.22 : 1.24,
    );
  }

  TextStyle _buildSubStyle(
    bool isLightDocked,
    LiquidColors colors,
    bool isActive,
  ) {
    final subSize = (widget.fontSize * 0.58).clamp(12.0, 17.0);
    final baseColor = isLightDocked
        ? colors.labelSecondary
        : Colors.white.withValues(alpha: isActive ? 0.72 : 0.56);
    return LiquidTypography.subhead.copyWith(
      fontSize: subSize,
      fontWeight: FontWeight.w500,
      height: 1.32,
      color: baseColor,
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }
}

class _DepthMetrics {
  const _DepthMetrics({required this.blur, required this.alpha});
  final double blur;
  final double alpha;
}

_DepthMetrics _resolveDepthMetrics({
  required int distance,
  required bool isPlaying,
  required bool browsing,
}) {
  if (distance == 0) {
    return const _DepthMetrics(blur: 0.0, alpha: 1.0);
  }
  final double baseBlur;
  final double baseAlpha;
  if (distance == 1) {
    baseBlur = 1.2;
    baseAlpha = 0.38;
  } else if (distance == -1) {
    baseBlur = 2.0;
    baseAlpha = 0.26;
  } else if (distance.abs() == 2) {
    baseBlur = 3.2;
    baseAlpha = 0.22;
  } else {
    baseBlur = 5.0;
    baseAlpha = 0.16;
  }

  if (browsing) {
    return _DepthMetrics(
      blur: 0.0,
      alpha: math.max(baseAlpha, 0.56),
    );
  }
  return _DepthMetrics(
    blur: isPlaying ? baseBlur : baseBlur * 0.65,
    alpha: baseAlpha,
  );
}

/// Breathing three-dot interlude indicator shown during gaps >= 910ms.
class InterludeDotsTile extends StatefulWidget {
  const InterludeDotsTile({
    super.key,
    required this.isActive,
    required this.isPlaying,
    required this.isLightSurface,
  });

  final bool isActive;
  final bool isPlaying;
  final bool isLightSurface;

  @override
  State<InterludeDotsTile> createState() => _InterludeDotsTileState();
}

class _InterludeDotsTileState extends State<InterludeDotsTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(InterludeDotsTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = widget.isActive && widget.isPlaying && !disableAnim;
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dotColor = widget.isLightSurface ? Colors.black87 : Colors.white;
    return AnimatedOpacity(
      opacity: widget.isActive ? 1.0 : 0.24,
      duration: const Duration(milliseconds: 240),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(3, (index) {
                final phase = (_controller.value * 2 * math.pi) - index * 0.65;
                final wave = 0.5 + 0.5 * math.sin(phase);
                final scale = widget.isActive ? 1.0 + 0.25 * wave : 1.0;
                final alpha = widget.isActive ? 0.38 + 0.55 * wave : 0.35;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dotColor.withValues(alpha: alpha),
                      ),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}

/// Computes whether an interlude row should appear before [index] in [lines].
bool hasInterludeBefore(List<LyricLine> lines, int index) {
  if (lines.isEmpty || index < 0 || index >= lines.length) return false;
  if (index == 0) {
    return lines.first.timeMs >= 910;
  }
  final prev = lines[index - 1];
  final curr = lines[index];
  if (prev.words.isNotEmpty) {
    final lastWord = prev.words.last;
    final prevEnd = lastWord.startMs + lastWord.durationMs;
    return (curr.timeMs - prevEnd) >= 910;
  }
  return (curr.timeMs - prev.timeMs) >= 5000;
}
