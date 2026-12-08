import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/model/audio_effect_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';

const double _eqPlotHeight = 148.0;
const double _eqPlotInset = 12.0;

/// 10-band vertical faders (`31..16K Hz`, `±12 dB`) overlaid on a live Bezier
/// response curve with a soft-limiter indicator.
class EqualizerCurveSection extends StatefulWidget {
  const EqualizerCurveSection({
    super.key,
    required this.bandGainsDb,
    required this.effectiveGainsDb,
    required this.enabled,
    required this.limiterEngaged,
    required this.onBandChanged,
  });

  final List<double> bandGainsDb;
  final List<double> effectiveGainsDb;
  final bool enabled;
  final bool limiterEngaged;
  final void Function(int bandIndex, double gainDb) onBandChanged;

  @override
  State<EqualizerCurveSection> createState() => _EqualizerCurveSectionState();
}

class _EqualizerCurveSectionState extends State<EqualizerCurveSection> {
  int _activeBand = -1;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final eqAccent = widget.enabled ? colors.accent : colors.labelTertiary;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.labelPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '10 段均衡器',
                style: LiquidTypography.bodyMedium.copyWith(
                  color: colors.labelPrimary,
                ),
              ),
              const Spacer(),
              SoftLimiterBadge(
                engaged: widget.limiterEngaged,
                colors: colors,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _DbScaleAxis(colors: colors),
              Expanded(
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      height: _eqPlotHeight,
                      child: Stack(
                        children: <Widget>[
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: EqualizerCurvePainter(
                                  gainsDb: widget.effectiveGainsDb,
                                  accent: eqAccent,
                                  railColor: colors.separator.withValues(
                                    alpha: 0.65,
                                  ),
                                  baselineColor: colors.separator,
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: Row(
                              children: List<Widget>.generate(
                                eqBandFrequenciesHz.length,
                                (index) => Expanded(
                                  child: _BandFaderTrack(
                                    key: ValueKey<String>(
                                      'eq_fader_${eqBandFrequenciesHz[index]}',
                                    ),
                                    frequencyLabel: eqBandLabels[index],
                                    gainDb: widget.bandGainsDb[index],
                                    active: _activeBand == index,
                                    enabled: widget.enabled,
                                    colors: colors,
                                    onActiveChanged: (isActive) {
                                      setState(
                                        () => _activeBand = isActive ? index : -1,
                                      );
                                    },
                                    onChanged: (next) =>
                                        widget.onBandChanged(index, next),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: List<Widget>.generate(
                        eqBandLabels.length,
                        (index) => Expanded(
                          child: Text(
                            eqBandLabels[index],
                            textAlign: TextAlign.center,
                            style: LiquidTypography.tabular(
                              LiquidTypography.micro,
                            ).copyWith(
                              color: _activeBand == index
                                  ? colors.accent
                                  : colors.labelTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Indicator badge lighting up when computed EQ headroom engages soft limiter.
class SoftLimiterBadge extends StatelessWidget {
  const SoftLimiterBadge({
    super.key,
    required this.engaged,
    required this.colors,
  });

  final bool engaged;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    final ledColor = engaged ? const Color(0xFFFF9F0A) : colors.labelTertiary;
    return Semantics(
      label: engaged ? '软限幅器已激活' : '软限幅器待命',
      child: Container(
        key: const ValueKey<String>('soft_limiter_indicator'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: engaged
              ? const Color(0xFFFF9F0A).withValues(alpha: 0.16)
              : colors.labelPrimary.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: engaged
                ? const Color(0xFFFF9F0A).withValues(alpha: 0.65)
                : colors.separator,
            width: 0.75,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ledColor,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              engaged ? '软限幅激活' : '软限幅待命',
              style: LiquidTypography.micro.copyWith(
                color: engaged ? const Color(0xFFFF9F0A) : colors.labelSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DbScaleAxis extends StatelessWidget {
  const _DbScaleAxis({required this.colors});
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    final style = LiquidTypography.tabular(
      LiquidTypography.micro,
    ).copyWith(color: colors.labelTertiary, fontSize: 9.5);

    return SizedBox(
      width: 26,
      height: _eqPlotHeight,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('+12', style: style),
            ),
            Text('0', style: style),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('-12', style: style),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandFaderTrack extends StatelessWidget {
  const _BandFaderTrack({
    super.key,
    required this.frequencyLabel,
    required this.gainDb,
    required this.active,
    required this.enabled,
    required this.colors,
    required this.onActiveChanged,
    required this.onChanged,
  });

  final String frequencyLabel;
  final double gainDb;
  final bool active;
  final bool enabled;
  final LiquidColors colors;
  final ValueChanged<bool> onActiveChanged;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final fraction = ((eqMaxDb - gainDb) / (eqMaxDb - eqMinDb)).clamp(0.0, 1.0);
    final knobSize = active ? 15.0 : 11.5;
    final travel = _eqPlotHeight - (_eqPlotInset * 2);
    final top = _eqPlotInset + (travel * fraction) - (knobSize / 2);
    final ringColor = enabled ? colors.accent : colors.labelTertiary;

    return Semantics(
      label: '$frequencyLabel Hz 频段',
      value: '${gainDb.toStringAsFixed(1)} dB',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _emitFromDy(d.localPosition.dy),
        onVerticalDragStart: (d) {
          onActiveChanged(true);
          _emitFromDy(d.localPosition.dy);
        },
        onVerticalDragUpdate: (d) => _emitFromDy(d.localPosition.dy),
        onVerticalDragEnd: (_) => onActiveChanged(false),
        onVerticalDragCancel: () => onActiveChanged(false),
        child: Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[
            Positioned(
              top: top,
              child: Container(
                width: knobSize,
                height: knobSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: enabled
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.85),
                  border: Border.all(
                    color: ringColor,
                    width: active ? 2.0 : 1.5,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: active ? 4 : 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _emitFromDy(double dy) {
    final travel = math.max(1.0, _eqPlotHeight - (_eqPlotInset * 2));
    final frac = ((dy - _eqPlotInset) / travel).clamp(0.0, 1.0);
    final raw = eqMaxDb - frac * (eqMaxDb - eqMinDb);
    onChanged(raw.clamp(eqMinDb, eqMaxDb).toDouble());
  }
}

/// CustomPainter rendering the 10-band smooth cubic Bezier EQ response curve.
class EqualizerCurvePainter extends CustomPainter {
  const EqualizerCurvePainter({
    required this.gainsDb,
    required this.accent,
    required this.railColor,
    required this.baselineColor,
  });

  final List<double> gainsDb;
  final Color accent;
  final Color railColor;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || gainsDb.isEmpty) return;

    final baseline = size.height / 2;
    const inset = _eqPlotInset;
    final span = math.max(1.0, size.height - 2 * inset);
    final step = size.width / gainsDb.length;

    final points = List<Offset>.generate(gainsDb.length, (i) {
      final x = step * (i + 0.5);
      final y = inset + span * (eqMaxDb - gainsDb[i]) / (eqMaxDb - eqMinDb);
      return Offset(x, y);
    });

    canvas.drawLine(
      Offset(0, inset),
      Offset(size.width, inset),
      Paint()
        ..color = baselineColor.withValues(alpha: 0.35)
        ..strokeWidth = 0.75,
    );
    canvas.drawLine(
      Offset(0, baseline),
      Offset(size.width, baseline),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(0, size.height - inset),
      Offset(size.width, size.height - inset),
      Paint()
        ..color = baselineColor.withValues(alpha: 0.35)
        ..strokeWidth = 0.75,
    );

    final railPaint = Paint()
      ..color = railColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final activeRailPaint = Paint()
      ..color = accent.withValues(alpha: 0.48)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    for (final pt in points) {
      canvas.drawLine(
        Offset(pt.dx, inset),
        Offset(pt.dx, size.height - inset),
        railPaint,
      );
      if ((pt.dy - baseline).abs() > 1.0) {
        canvas.drawLine(Offset(pt.dx, baseline), pt, activeRailPaint);
      }
    }

    final curvePath = _buildBezierPath(points);
    final fillPath = Path.from(curvePath)
      ..lineTo(points.last.dx, baseline)
      ..lineTo(points.first.dx, baseline)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          accent.withValues(alpha: 0.22),
          Colors.transparent,
          accent.withValues(alpha: 0.22),
        ],
        stops: const <double>[0.0, 0.5, 1.0],
      ).createShader(Offset.zero & size);

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(
      curvePath,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  Path _buildBezierPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final left = points[i];
      final right = points[i + 1];
      final midX = (left.dx + right.dx) / 2;
      path.cubicTo(midX, left.dy, midX, right.dy, right.dx, right.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant EqualizerCurvePainter oldDelegate) {
    return !listEquals(gainsDb, oldDelegate.gainsDb) ||
        accent != oldDelegate.accent ||
        railColor != oldDelegate.railColor ||
        baselineColor != oldDelegate.baselineColor;
  }
}
