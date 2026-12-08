import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';

/// Standard scroll padding matching [DesktopShell]'s titlebar and playback bar.
const EdgeInsets contentPagePadding = EdgeInsets.fromLTRB(28, 60, 28, 108);

/// Skeleton loading placeholder for content pages.
class ContentLoadingView extends StatelessWidget {
  const ContentLoadingView({super.key, this.message = '正在加载内容...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _SkeletonBar(width: 220, height: 22, colors: colors),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              for (var i = 0; i < 4; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 14),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.secondarySurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          for (var i = 0; i < 4; i++) ...<Widget>[
            _SkeletonBar(width: double.infinity, height: 48, colors: colors),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Center(
            child: Text(
              message,
              style: LiquidTypography.caption.copyWith(
                color: colors.labelTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({
    required this.width,
    required this.height,
    required this.colors,
  });

  final double width;
  final double height;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.secondarySurface,
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }
}

/// Error state view with retry CTA.
class ContentErrorView extends StatelessWidget {
  const ContentErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_rounded, size: 40, color: colors.labelTertiary),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: LiquidTypography.body.copyWith(color: colors.labelSecondary),
            ),
            const SizedBox(height: 16),
            LiquidCapsuleButton(
              filledAccent: true,
              onPressed: onRetry,
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty state view with icon, message, and optional action.
class ContentEmptyView extends StatelessWidget {
  const ContentEmptyView({
    super.key,
    this.icon = Icons.library_music_outlined,
    required this.message,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 40, color: colors.labelTertiary),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: LiquidTypography.trackHeadline.copyWith(
                color: colors.labelPrimary,
              ),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: LiquidTypography.subhead.copyWith(
                  color: colors.labelSecondary,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 16),
              LiquidCapsuleButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
