import 'package:flutter/physics.dart';

/// Computes concentric inner corner radius from [outerRadius] and [padding].
double concentricRadius(
  double outerRadius,
  double padding, {
  double min = 6.0,
}) {
  final lower = min < outerRadius ? min : outerRadius;
  return (outerRadius - padding).clamp(lower, outerRadius).toDouble();
}

/// Spring curves and timing constants for Liquid Glass micro-interactions.
abstract final class LiquidMotion {
  static const SpringDescription springSnappy = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 35.6,
  );

  static const SpringDescription springGentle = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 30.8,
  );

  static const SpringDescription springBouncy = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 23.8,
  );

  static const SpringDescription springFluid = SpringDescription(
    mass: 1.0,
    stiffness: 220.0,
    damping: 27.3,
  );

  static const Duration fast = Duration(milliseconds: 160);
  static const Duration regular = Duration(milliseconds: 280);
  static const Duration crossfadeBg = Duration(milliseconds: 900);
}
