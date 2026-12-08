import 'package:material_ui/material_ui.dart';

import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'cover_art.dart';

/// Horizontal shelf with a `›` section header and hover `<` / `>` page buttons.
class ShelfSection extends StatefulWidget {
  const ShelfSection({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    required this.height,
    this.onHeaderTap,
    this.spacing = 16,
    this.scrollStep = 420,
  });

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double height;
  final VoidCallback? onHeaderTap;
  final double spacing;
  final double scrollStep;

  @override
  State<ShelfSection> createState() => _ShelfSectionState();
}

class _ShelfSectionState extends State<ShelfSection> {
  final ScrollController _controller = ScrollController();
  bool _hovered = false;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateScrollBounds);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollBounds());
  }

  @override
  void didUpdateWidget(ShelfSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollBounds());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_updateScrollBounds);
    _controller.dispose();
    super.dispose();
  }

  void _updateScrollBounds() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final left = pos.pixels > 4;
    final right = pos.pixels < pos.maxScrollExtent - 4;
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _pageBy(double delta) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: LiquidMotion.regular,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _ShelfHeader(
          title: widget.title,
          colors: colors,
          onTap: widget.onHeaderTap,
        ),
        const SizedBox(height: 12),
        MouseRegion(
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: SizedBox(
            height: widget.height,
            child: Stack(
              children: <Widget>[
                ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.itemCount,
                  separatorBuilder: (_, _) => SizedBox(width: widget.spacing),
                  itemBuilder: widget.itemBuilder,
                ),
                if (_hovered && _canScrollLeft)
                  _PagingArrow(
                    isLeft: true,
                    onTap: () => _pageBy(-widget.scrollStep),
                  ),
                if (_hovered && _canScrollRight)
                  _PagingArrow(
                    isLeft: false,
                    onTap: () => _pageBy(widget.scrollStep),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }
}

class _ShelfHeader extends StatelessWidget {
  const _ShelfHeader({
    required this.title,
    required this.colors,
    this.onTap,
  });

  final String title;
  final LiquidColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          title,
          style: LiquidTypography.sectionTitle.copyWith(
            color: colors.labelPrimary,
          ),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, size: 22, color: colors.labelSecondary),
      ],
    );
    if (onTap == null) return content;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class _PagingArrow extends StatelessWidget {
  const _PagingArrow({required this.isLeft, required this.onTap});

  final bool isLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Positioned(
      left: isLeft ? 8 : null,
      right: isLeft ? null : 8,
      top: 0,
      bottom: 40,
      child: Center(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.elevatedSurface.withValues(alpha: 0.92),
                shape: BoxShape.circle,
                border: Border.all(color: colors.glassRimTop, width: 0.75),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: colors.glassShadow,
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  isLeft ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.labelPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 1:1 172dp square shelf card for playlists, albums, or circular artists.
class SquareMediaTile extends StatefulWidget {
  const SquareMediaTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onTap,
    this.size = 172,
    this.circular = false,
    this.badge,
    this.onPlayTap,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onTap;
  final double size;
  final bool circular;
  final String? badge;
  final VoidCallback? onPlayTap;

  @override
  State<SquareMediaTile> createState() => _SquareMediaTileState();
}

class _SquareMediaTileState extends State<SquareMediaTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final radius = widget.circular ? widget.size / 2 : 12.0;

    return SizedBox(
      width: widget.size,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: widget.circular
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: <Widget>[
              _buildCoverBox(colors, radius),
              const SizedBox(height: 8),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.bodyMedium.copyWith(
                  color: colors.labelPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.caption.copyWith(
                  color: colors.labelSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCoverBox(LiquidColors colors, double radius) {
    return AnimatedScale(
      scale: _hovered ? 1.03 : 1.0,
      duration: LiquidMotion.fast,
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: LiquidMotion.fast,
        curve: Curves.easeOutCubic,
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: _hovered
              ? <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: colors.isDark ? 0.36 : 0.14,
                    ),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            CoverArt(
              url: widget.imageUrl,
              width: widget.size,
              height: widget.size,
              borderRadius: radius,
              placeholderIcon: widget.circular
                  ? Icons.person_rounded
                  : Icons.album_rounded,
            ),
            if (widget.badge != null && widget.badge!.isNotEmpty)
              Positioned(
                top: 8,
                left: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.75,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    child: Text(
                      widget.badge!,
                      style: LiquidTypography.micro.copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
            if (widget.onPlayTap != null)
              Positioned(
                right: 10,
                bottom: 10,
                child: IgnorePointer(
                  ignoring: !_hovered,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1.0 : 0.0,
                    duration: LiquidMotion.fast,
                    curve: Curves.easeOutCubic,
                    child: AnimatedScale(
                      scale: _hovered ? 1.0 : 0.85,
                      duration: LiquidMotion.fast,
                      curve: Curves.easeOutCubic,
                      child: GestureDetector(
                        onTap: widget.onPlayTap,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 0.75,
                            ),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 16:10 editorial spotlight card with bottom Liquid Glass Clear scrim.
class EditorialMediaCard extends StatefulWidget {
  const EditorialMediaCard({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onTap,
    this.width = 304,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onTap;
  final double width;

  @override
  State<EditorialMediaCard> createState() => _EditorialMediaCardState();
}

class _EditorialMediaCardState extends State<EditorialMediaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final height = widget.width * 10 / 16;
    return SizedBox(
      width: widget.width,
      height: height,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _hovered ? 1.015 : 1.0,
            duration: LiquidMotion.fast,
            curve: Curves.easeOutCubic,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CoverArt(
                    url: widget.imageUrl,
                    width: widget.width,
                    height: height,
                    borderRadius: 16,
                  ),
                  _EditorialScrim(
                    eyebrow: widget.eyebrow,
                    title: widget.title,
                    subtitle: widget.subtitle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorialScrim extends StatelessWidget {
  const _EditorialScrim({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });

  final String eyebrow;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.transparent,
              Colors.black.withValues(alpha: 0.72),
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 24, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.52),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                    width: 0.75,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Text(
                    eyebrow,
                    style: LiquidTypography.micro.copyWith(color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.trackHeadline.copyWith(color: Colors.white),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.caption.copyWith(
                  color: Colors.white.withValues(alpha: 0.80),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
