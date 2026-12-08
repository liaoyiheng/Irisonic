import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model/catalog_models.dart';

/// Maximum clock lead in milliseconds for sub-frame lyric sweep extrapolation.
const int lyricClockMaxLeadMs = 120;

const int _sustainedWordMinMs = 450;
const int _bloomTailHoldMs = 260;
const int _attackFloatMs = 180;

/// Sharp word-by-word lyric renderer.
///
/// Subscribes only active word-timed lines to [positionListenable] so position
/// ticks never trigger widget rebuilds or repaints of inactive lines.
class TimedLyricText extends StatefulWidget {
  const TimedLyricText({
    super.key,
    required this.line,
    required this.style,
    required this.upcomingColor,
    required this.sungColor,
    required this.positionListenable,
    this.active = false,
    this.enableGlow = true,
    this.textAlign = TextAlign.start,
  });

  final LyricLine line;
  final TextStyle style;
  final Color upcomingColor;
  final Color sungColor;
  final ValueListenable<int> positionListenable;
  final bool active;
  final bool enableGlow;
  final TextAlign textAlign;

  @override
  State<TimedLyricText> createState() => _TimedLyricTextState();
}

class _TimedLyricTextState extends State<TimedLyricText> {
  _LyricTextLayoutCache? _cache;

  _LyricTextLayoutCache _ensureCache(double maxWidth) {
    final existing = _cache;
    if (existing != null &&
        existing.line == widget.line &&
        existing.style == widget.style &&
        existing.textAlign == widget.textAlign &&
        existing.upcomingColor == widget.upcomingColor &&
        existing.sungColor == widget.sungColor &&
        existing.enableGlow == widget.enableGlow &&
        (existing.maxWidth - maxWidth).abs() < 0.5) {
      return existing;
    }
    existing?.dispose();
    final rebuilt = _LyricTextLayoutCache.build(
      line: widget.line,
      style: widget.style,
      textAlign: widget.textAlign,
      upcomingColor: widget.upcomingColor,
      sungColor: widget.sungColor,
      enableGlow: widget.enableGlow,
      maxWidth: maxWidth,
    );
    _cache = rebuilt;
    return rebuilt;
  }

  @override
  void dispose() {
    _cache?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 600.0;
        final cache = _ensureCache(maxWidth);
        final listenable =
            (widget.active && widget.line.words.isNotEmpty)
                ? widget.positionListenable
                : null;

        return RepaintBoundary(
          child: CustomPaint(
            size: cache.size,
            painter: _TimedLyricPainter(
              cache: cache,
              sungColor: widget.sungColor,
              active: widget.active,
              enableGlow: widget.enableGlow,
              positionListenable: listenable,
            ),
          ),
        );
      },
    );
  }
}

class _WordSegment {
  const _WordSegment({
    required this.rect,
    required this.rtl,
    required this.isRowStart,
    required this.isRowEnd,
  });

  final Rect rect;
  final bool rtl;
  final bool isRowStart;
  final bool isRowEnd;
}

class _LyricTextLayoutCache {
  _LyricTextLayoutCache({
    required this.line,
    required this.style,
    required this.textAlign,
    required this.upcomingColor,
    required this.sungColor,
    required this.enableGlow,
    required this.maxWidth,
    required this.upcomingPainter,
    required this.sungPainter,
    required this.size,
    required this.segments,
  });

  final LyricLine line;
  final TextStyle style;
  final TextAlign textAlign;
  final Color upcomingColor;
  final Color sungColor;
  final bool enableGlow;
  final double maxWidth;
  final TextPainter upcomingPainter;
  final TextPainter sungPainter;
  final Size size;
  final List<List<_WordSegment>> segments;

  static _LyricTextLayoutCache build({
    required LyricLine line,
    required TextStyle style,
    required TextAlign textAlign,
    required Color upcomingColor,
    required Color sungColor,
    required bool enableGlow,
    required double maxWidth,
  }) {
    final upcomingPainter = TextPainter(
      text: TextSpan(
        text: line.text,
        style: style.copyWith(color: upcomingColor),
      ),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

    final glowShadow = enableGlow
        ? Shadow(color: sungColor.withValues(alpha: 0.28), blurRadius: 16)
        : null;
    final sungPainter = TextPainter(
      text: TextSpan(
        text: line.text,
        style: style.copyWith(
          color: sungColor,
          shadows: glowShadow != null ? <Shadow>[glowShadow] : const <Shadow>[],
        ),
      ),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

    final segments = _extractSegments(upcomingPainter, line, style);
    final size = Size(
      maxWidth.isFinite ? maxWidth : upcomingPainter.width,
      upcomingPainter.height,
    );

    return _LyricTextLayoutCache(
      line: line,
      style: style,
      textAlign: textAlign,
      upcomingColor: upcomingColor,
      sungColor: sungColor,
      enableGlow: enableGlow,
      maxWidth: maxWidth,
      upcomingPainter: upcomingPainter,
      sungPainter: sungPainter,
      size: size,
      segments: segments,
    );
  }

  static List<List<_WordSegment>> _extractSegments(
    TextPainter painter,
    LyricLine line,
    TextStyle style,
  ) {
    if (line.words.isEmpty || line.text.isEmpty) {
      return const <List<_WordSegment>>[];
    }
    final result = <List<_WordSegment>>[];
    var cursor = 0;

    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      if (word.text.isEmpty || cursor >= line.text.length) {
        result.add(const <_WordSegment>[]);
        continue;
      }
      final start = cursor;
      final end = (start + word.text.length).clamp(0, line.text.length);
      cursor = end;
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      );
      if (boxes.isEmpty) {
        result.add(const <_WordSegment>[]);
        continue;
      }
      final wordSegments = <_WordSegment>[];
      for (var b = 0; b < boxes.length; b++) {
        final box = boxes[b];
        wordSegments.add(_WordSegment(
          rect: Rect.fromLTRB(box.left, box.top, box.right, box.bottom),
          rtl: box.direction == TextDirection.rtl,
          isRowStart: b == 0,
          isRowEnd: b == boxes.length - 1,
        ));
      }
      result.add(wordSegments);
    }
    return result;
  }

  void dispose() {
    upcomingPainter.dispose();
    sungPainter.dispose();
  }
}

class _TimedLyricPainter extends CustomPainter {
  _TimedLyricPainter({
    required this.cache,
    required this.sungColor,
    required this.active,
    required this.enableGlow,
    required this.positionListenable,
  }) : super(repaint: positionListenable);

  final _LyricTextLayoutCache cache;
  final Color sungColor;
  final bool active;
  final bool enableGlow;
  final ValueListenable<int>? positionListenable;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || cache.line.text.isEmpty) return;

    if (!active) {
      cache.upcomingPainter.paint(canvas, Offset.zero);
      return;
    }

    if (cache.line.words.isEmpty) {
      cache.sungPainter.paint(canvas, Offset.zero);
      return;
    }

    cache.upcomingPainter.paint(canvas, Offset.zero);

    final positionMs = positionListenable?.value ?? 0;
    final words = cache.line.words;
    if (words.every((w) => positionMs < w.startMs)) return;

    if (enableGlow) {
      _paintWordBlooms(canvas, positionMs);
    }
    _paintSweptForeground(canvas, size, positionMs);
  }

  void _paintWordBlooms(Canvas canvas, int positionMs) {
    final words = cache.line.words;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      if (i != words.length - 1 && word.durationMs < _sustainedWordMinMs) {
        continue;
      }
      final windowMs = math.max(1, word.durationMs + _bloomTailHoldMs);
      final elapsed = positionMs - word.startMs;
      if (elapsed < 0 || elapsed > windowMs) continue;

      final bloom = math.sin(math.pi * (elapsed / windowMs)).clamp(0.0, 1.0);
      if (bloom <= 0.01) continue;

      for (final seg in cache.segments[i]) {
        final radius = math.max(
          math.max(seg.rect.width, seg.rect.height) * 0.95,
          24.0,
        );
        final haloPaint = Paint()
          ..shader = ui.Gradient.radial(
            seg.rect.center,
            radius,
            <Color>[
              sungColor.withValues(alpha: 0.24 * bloom),
              sungColor.withValues(alpha: 0.08 * bloom),
              sungColor.withValues(alpha: 0.0),
            ],
            const <double>[0.0, 0.5, 1.0],
          );
        canvas.drawCircle(seg.rect.center, radius, haloPaint);
      }
    }
  }

  void _paintSweptForeground(
    Canvas canvas,
    Size size,
    int positionMs,
  ) {
    final layerBounds = Rect.fromLTWH(-16, -16, size.width + 32, size.height + 32);
    final attackOffsetY = _computeAttackOffsetY(positionMs);

    canvas.saveLayer(layerBounds, Paint());
    if (attackOffsetY != 0.0) {
      canvas.translate(0, attackOffsetY);
    }
    cache.sungPainter.paint(canvas, Offset.zero);

    canvas.saveLayer(layerBounds, Paint()..blendMode = BlendMode.dstIn);
    final words = cache.line.words;
    final lineHeight = cache.style.fontSize != null
        ? cache.style.fontSize! * (cache.style.height ?? 1.22)
        : 28.0;
    final fadeWidth = (0.4 * lineHeight).clamp(12.0, 20.0);

    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      if (positionMs < word.startMs) continue;
      final fraction = word.durationMs <= 0
          ? 1.0
          : ((positionMs - word.startMs) / word.durationMs).clamp(0.0, 1.0);
      _paintWordMask(canvas, cache.segments[i], fraction, fadeWidth);
    }
    canvas.restore();
    canvas.restore();
  }

  double _computeAttackOffsetY(int positionMs) {
    for (final word in cache.line.words) {
      final elapsed = positionMs - word.startMs;
      if (elapsed >= 0 && elapsed < _attackFloatMs) {
        final t = elapsed / _attackFloatMs;
        final ease = 1.0 - math.pow(1.0 - t, 3);
        return -2.5 * math.sin(math.pi * ease);
      }
    }
    return 0.0;
  }

  void _paintWordMask(
    Canvas canvas,
    List<_WordSegment> segments,
    double fraction,
    double fadeWidth,
  ) {
    var totalWidth = 0.0;
    for (final seg in segments) {
      totalWidth += seg.rect.width;
    }
    if (totalWidth <= 0 || fraction <= 0) return;

    var remaining = totalWidth * fraction.clamp(0.0, 1.0);
    for (final seg in segments) {
      if (remaining <= 0) break;
      final segWidth = seg.rect.width;
      if (segWidth <= 0) continue;
      final segFrac = (remaining / segWidth).clamp(0.0, 1.0);
      _paintSegmentMask(canvas, seg, segFrac, fadeWidth);
      remaining -= segWidth;
    }
  }

  void _paintSegmentMask(
    Canvas canvas,
    _WordSegment seg,
    double fraction,
    double fadeWidth,
  ) {
    final top = seg.rect.top - 10.0;
    final height = (seg.rect.bottom + 10.0) - top;
    final leftPad = seg.isRowStart ? 14.0 : 0.0;
    final rightPad = seg.isRowEnd ? 14.0 : 0.0;

    if (fraction >= 0.999) {
      canvas.drawRect(
        Rect.fromLTWH(
          seg.rect.left - leftPad,
          top,
          (seg.rect.right + rightPad) - (seg.rect.left - leftPad),
          height,
        ),
        Paint()..color = Colors.white,
      );
      return;
    }

    final travel = seg.rect.width + fadeWidth;
    final double rectLeft;
    final double rectRight;
    final ui.Shader shader;
    if (!seg.rtl) {
      final fadeEnd = seg.rect.left + travel * fraction;
      rectLeft = seg.rect.left - leftPad;
      rectRight = math.min(fadeEnd, seg.rect.right + rightPad);
      shader = ui.Gradient.linear(
        Offset(fadeEnd - fadeWidth, 0),
        Offset(fadeEnd, 0),
        const <Color>[Colors.white, Color(0x00FFFFFF)],
      );
    } else {
      final fadeStart = seg.rect.right - travel * fraction;
      rectLeft = math.max(fadeStart, seg.rect.left - leftPad);
      rectRight = seg.rect.right + rightPad;
      shader = ui.Gradient.linear(
        Offset(fadeStart, 0),
        Offset(fadeStart + fadeWidth, 0),
        const <Color>[Color(0x00FFFFFF), Colors.white],
      );
    }

    if (rectRight > rectLeft) {
      canvas.drawRect(
        Rect.fromLTRB(rectLeft, top, rectRight, top + height),
        Paint()..shader = shader,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimedLyricPainter oldDelegate) {
    return oldDelegate.cache != cache ||
        oldDelegate.sungColor != sungColor ||
        oldDelegate.active != active ||
        oldDelegate.enableGlow != enableGlow ||
        oldDelegate.positionListenable != positionListenable;
  }
}
