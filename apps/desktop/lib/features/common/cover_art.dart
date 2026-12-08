import 'package:material_ui/material_ui.dart';

import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import 'content_services.dart';
import 'track_cover_cache.dart';

/// Rounded network cover art with graceful placeholder/error fallback, browser
/// CDN headers, optional lazy `getPic` hydration for [track], and smooth fade-in.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.url,
    this.track,
    this.width,
    this.height,
    this.borderRadius = 10,
    this.fit = BoxFit.cover,
    this.placeholderIcon = Icons.music_note_rounded,
    this.imageBuilder,
  });

  final String? url;
  final MusicInfo? track;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final IconData placeholderIcon;
  final CoverImageBuilder? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final direct = normalizeCatalogCoverUrl(url ?? track?.picUrl);
    if (direct != null || track == null) {
      return _buildFrame(context, direct);
    }
    final cache = ContentScope.maybeOf(context)?.services.coverCache;
    if (cache == null) {
      return _buildFrame(context, null);
    }
    return ListenableBuilder(
      listenable: cache,
      builder: (context, _) => _buildFrame(context, cache.resolve(track!)),
    );
  }

  Widget _buildFrame(BuildContext context, String? normalized) {
    final colors = LiquidColors.of(context);
    final customBuilder =
        imageBuilder ?? ContentScope.maybeOf(context)?.services.coverImageBuilder;

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: SizedBox(
          width: width,
          height: height,
          child: normalized == null
              ? _CoverPlaceholder(colors: colors, icon: placeholderIcon)
              : _buildImage(context, colors, normalized, customBuilder),
        ),
      ),
    );
  }

  Widget _buildImage(
    BuildContext context,
    LiquidColors colors,
    String normalizedUrl,
    CoverImageBuilder? customBuilder,
  ) {
    if (customBuilder != null) {
      return customBuilder(
        context,
        normalizedUrl,
        width: width,
        height: height,
        fit: fit,
      );
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final cw = (width != null && width!.isFinite && width! > 0)
        ? (width! * dpr).round().clamp(48, 512)
        : null;
    final ch = (height != null && height!.isFinite && height! > 0)
        ? (height! * dpr).round().clamp(48, 512)
        : null;
    return Image.network(
      normalizedUrl,
      headers: coverImageHeaders(normalizedUrl),
      width: width,
      height: height,
      cacheWidth: cw,
      cacheHeight: ch,
      fit: fit,
      filterQuality: FilterQuality.low,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _CoverPlaceholder(colors: colors, icon: placeholderIcon),
            AnimatedOpacity(
              opacity: frame == null ? 0.0 : 1.0,
              duration: LiquidMotion.fast,
              curve: Curves.easeOutCubic,
              child: child,
            ),
          ],
        );
      },
      errorBuilder: (_, _, _) =>
          _CoverPlaceholder(colors: colors, icon: placeholderIcon),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.colors, required this.icon});

  final LiquidColors colors;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.secondarySurface,
            colors.tertiarySurface,
          ],
        ),
      ),
      child: Center(
        child: Icon(icon, size: 22, color: colors.labelTertiary),
      ),
    );
  }
}

/// Three-bar equalizer indicator shown on the currently active track row.
class EqualizerBars extends StatefulWidget {
  const EqualizerBars({
    super.key,
    required this.isPlaying,
    this.color,
    this.size = 16,
  });

  final bool isPlaying;
  final Color? color;
  final double size;

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.isPlaying) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isPlaying && _controller.isAnimating) {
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
    final barColor = widget.color ?? LiquidColors.of(context).accent;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = widget.isPlaying ? _controller.value : 0.35;
          final h1 = 0.35 + 0.65 * ((t + 0.15) % 1.0);
          final h2 = 0.35 + 0.65 * ((1.0 - t + 0.3) % 1.0);
          final h3 = 0.35 + 0.65 * ((t * 0.8 + 0.5) % 1.0);
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              _bar(barColor, widget.size * h1),
              _bar(barColor, widget.size * h2),
              _bar(barColor, widget.size * h3),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(Color color, double height) {
    return Container(
      width: 2.5,
      height: height.clamp(3.0, widget.size),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
  }
}
