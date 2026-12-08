import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/cover_art.dart';

/// Horizontal hero header (220dp cover + meta + equal-width Play/Shuffle capsules).
class DetailHorizontalHero extends StatelessWidget {
  const DetailHorizontalHero({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.hasTracks,
    required this.onPlayAll,
    required this.onShuffleAll,
    this.eyebrow,
    this.subtitle,
    this.description,
    this.onSubtitleTap,
  });

  final String title;
  final String? coverUrl;
  final bool hasTracks;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffleAll;
  final String? eyebrow;
  final String? subtitle;
  final String? description;
  final VoidCallback? onSubtitleTap;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        final coverSize = compact ? 156.0 : 220.0;
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              CoverArt(url: coverUrl, width: coverSize, height: coverSize, borderRadius: 16),
              const SizedBox(height: 16),
              _HeroMetaColumn(
                title: title,
                eyebrow: eyebrow,
                subtitle: subtitle,
                description: description,
                hasTracks: hasTracks,
                onPlayAll: onPlayAll,
                onShuffleAll: onShuffleAll,
                onSubtitleTap: onSubtitleTap,
                colors: colors,
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            CoverArt(url: coverUrl, width: coverSize, height: coverSize, borderRadius: 16),
            const SizedBox(width: 24),
            Expanded(
              child: _HeroMetaColumn(
                title: title,
                eyebrow: eyebrow,
                subtitle: subtitle,
                description: description,
                hasTracks: hasTracks,
                onPlayAll: onPlayAll,
                onShuffleAll: onShuffleAll,
                onSubtitleTap: onSubtitleTap,
                colors: colors,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeroMetaColumn extends StatelessWidget {
  const _HeroMetaColumn({
    required this.title,
    required this.eyebrow,
    required this.subtitle,
    required this.description,
    required this.hasTracks,
    required this.onPlayAll,
    required this.onShuffleAll,
    required this.onSubtitleTap,
    required this.colors,
  });

  final String title;
  final String? eyebrow;
  final String? subtitle;
  final String? description;
  final bool hasTracks;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffleAll;
  final VoidCallback? onSubtitleTap;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (eyebrow != null && eyebrow!.isNotEmpty) ...<Widget>[
          Text(
            eyebrow!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LiquidTypography.caption.copyWith(
              color: colors.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          _SubtitleText(
            subtitle: subtitle!,
            onTap: onSubtitleTap,
            colors: colors,
          ),
        ],
        if (description != null && description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            description!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
          ),
        ],
        const SizedBox(height: 18),
        DetailActionRow(
          hasTracks: hasTracks,
          onPlayAll: onPlayAll,
          onShuffleAll: onShuffleAll,
        ),
      ],
    );
  }
}

class _SubtitleText extends StatelessWidget {
  const _SubtitleText({
    required this.subtitle,
    required this.onTap,
    required this.colors,
  });

  final String subtitle;
  final VoidCallback? onTap;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: LiquidTypography.trackHeadline.copyWith(
        color: onTap != null ? colors.accent : colors.labelSecondary,
      ),
    );
    if (onTap == null) return text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: text),
    );
  }
}

/// Equal-width Play / Shuffle capsules plus disabled library utility buttons.
class DetailActionRow extends StatelessWidget {
  const DetailActionRow({
    super.key,
    required this.hasTracks,
    required this.onPlayAll,
    required this.onShuffleAll,
  });

  final bool hasTracks;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffleAll;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: <Widget>[
        SizedBox(
          width: 128,
          child: LiquidCapsuleButton(
            filledAccent: true,
            onPressed: hasTracks ? onPlayAll : null,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.play_arrow_rounded, size: 18),
                SizedBox(width: 4),
                Text('播放'),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 128,
          child: LiquidCapsuleButton(
            onPressed: hasTracks ? onShuffleAll : null,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.shuffle_rounded, size: 17),
                SizedBox(width: 5),
                Text('随机'),
              ],
            ),
          ),
        ),
        const LiquidIconButton(
          icon: Icons.favorite_border_rounded,
          tooltip: '收藏将在 Wave D4 接入',
          size: 34,
          iconSize: 18,
        ),
        const LiquidIconButton(
          icon: Icons.download_outlined,
          tooltip: '下载将在 Wave D4 接入',
          size: 34,
          iconSize: 18,
        ),
        const LiquidIconButton(
          icon: Icons.more_horiz_rounded,
          tooltip: '更多操作暂未接入',
          size: 34,
          iconSize: 18,
        ),
      ],
    );
  }
}

/// Live filter bar used in playlist and leaderboard detail pages.
class DetailFilterField extends StatelessWidget {
  const DetailFilterField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return LiquidGlassSurface(
      tier: LiquidGlassRenderTier.matte,
      showShadow: false,
      borderRadius: BorderRadius.circular(12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: <Widget>[
          Icon(Icons.filter_list_rounded, size: 16, color: colors.labelSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: LiquidTypography.body.copyWith(color: colors.labelPrimary),
              decoration: InputDecoration(
                hintText: '在列表中筛选歌曲、艺人或专辑...',
                hintStyle: LiquidTypography.subhead.copyWith(color: colors.labelTertiary),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            LiquidIconButton(
              icon: Icons.close_rounded,
              tooltip: '清除筛选',
              size: 24,
              iconSize: 14,
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
        ],
      ),
    );
  }
}
