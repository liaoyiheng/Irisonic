import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Four-color radial mesh gradient fallback when the fluid shader is unavailable.
class FluidMeshFallbackPainter extends CustomPainter {
  const FluidMeshFallbackPainter({
    required this.phase,
    this.lyricScrim = 0.0,
    this.palette = defaultPalette,
  });

  static const List<Color> defaultPalette = <Color>[
    Color(0xFF3B2F63),
    Color(0xFFFA2D48),
    Color(0xFF1C3D5A),
    Color(0xFF121216),
  ];

  final double phase;
  final double lyricScrim;
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final colors = _resolveColors();
    final rect = Offset.zero & size;

    canvas.drawRect(rect, Paint()..color = colors[3]);

    final maxSide = math.max(size.width, size.height);
    final centers = <Offset>[
      Offset(
        size.width * (0.28 + 0.14 * math.sin(phase)),
        size.height * (0.28 + 0.12 * math.cos(phase * 0.9)),
      ),
      Offset(
        size.width * (0.72 + 0.14 * math.cos(phase * 1.15)),
        size.height * (0.34 + 0.14 * math.sin(phase * 0.8)),
      ),
      Offset(
        size.width * (0.48 + 0.16 * math.sin(phase * 0.7 + 1.4)),
        size.height * (0.74 + 0.12 * math.cos(phase * 1.1)),
      ),
      Offset(
        size.width * (0.76 + 0.10 * math.cos(phase + 2.2)),
        size.height * (0.76 + 0.10 * math.sin(phase * 1.2)),
      ),
    ];

    for (var i = 0; i < 4; i++) {
      final radius = maxSide * (0.68 - i * 0.05);
      final lobeRect = Rect.fromCircle(center: centers[i], radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            colors[i].withValues(alpha: i == 3 ? 0.85 : 0.72),
            colors[i].withValues(alpha: 0),
          ],
        ).createShader(lobeRect);
      canvas.drawRect(rect, paint);
    }

    final scrim = lyricScrim.clamp(0.0, 1.0);
    if (scrim > 0) {
      canvas.drawRect(
        rect,
        Paint()..color = Colors.black.withValues(alpha: scrim * 0.28),
      );
    }
  }

  List<Color> _resolveColors() {
    if (palette.length >= 4) return palette;
    return <Color>[
      for (var i = 0; i < 4; i++)
        i < palette.length ? palette[i] : defaultPalette[i],
    ];
  }

  @override
  bool shouldRepaint(covariant FluidMeshFallbackPainter oldDelegate) {
    return phase != oldDelegate.phase ||
        lyricScrim != oldDelegate.lyricScrim ||
        !listEquals(palette, oldDelegate.palette);
  }
}
