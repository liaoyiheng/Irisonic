import 'package:material_ui/material_ui.dart';

import '../theme/liquid_colors.dart';

/// Overlays non-interactive top and bottom fade scrims over scrollable content.
class ScrollEdgeEffect extends StatelessWidget {
  const ScrollEdgeEffect({
    super.key,
    required this.child,
    this.topFadeHeight = 28,
    this.bottomFadeHeight = 32,
    this.fadeColor,
  });

  final Widget child;
  final double topFadeHeight;
  final double bottomFadeHeight;
  final Color? fadeColor;

  @override
  Widget build(BuildContext context) {
    final baseColor = fadeColor ?? LiquidColors.of(context).canvasBackground;
    return Stack(
      children: <Widget>[
        child,
        if (topFadeHeight > 0)
          _EdgeFadeScrim(
            height: topFadeHeight,
            isTop: true,
            color: baseColor,
          ),
        if (bottomFadeHeight > 0)
          _EdgeFadeScrim(
            height: bottomFadeHeight,
            isTop: false,
            color: baseColor,
          ),
      ],
    );
  }
}

class _EdgeFadeScrim extends StatelessWidget {
  const _EdgeFadeScrim({
    required this.height,
    required this.isTop,
    required this.color,
  });

  final double height;
  final bool isTop;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: isTop ? 0 : null,
      bottom: isTop ? null : 0,
      left: 0,
      right: 0,
      height: height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: isTop ? Alignment.topCenter : Alignment.bottomCenter,
              end: isTop ? Alignment.bottomCenter : Alignment.topCenter,
              colors: <Color>[color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}
