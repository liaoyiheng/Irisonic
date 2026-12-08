import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../lyrics/lyrics_overlay_controls.dart';

/// Three visual stages of [ImmersivePlayer] sharing a single widget subtree.
enum ImmersivePlayerStage { cover, lyrics, queue }

/// Four-corner `Clear` glass chrome overlay for [ImmersivePlayer].
class ImmersiveChrome extends StatelessWidget {
  const ImmersiveChrome({
    super.key,
    required this.visible,
    required this.stage,
    required this.snapshot,
    required this.playback,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.showTranslation,
    required this.showRomanization,
    required this.lyricFontSize,
    required this.onClose,
    required this.onSelectStage,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    required this.onFontSizeChanged,
    this.onOpenAudioFx,
    this.onOpenMiniPlayer,
  });

  final bool visible;
  final ImmersivePlayerStage stage;
  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final bool hasTranslation;
  final bool hasRomanization;
  final bool showTranslation;
  final bool showRomanization;
  final double lyricFontSize;
  final VoidCallback onClose;
  final ValueChanged<ImmersivePlayerStage> onSelectStage;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleRomanization;
  final ValueChanged<double> onFontSizeChanged;
  final VoidCallback? onOpenAudioFx;
  final VoidCallback? onOpenMiniPlayer;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 240),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: <Widget>[
              _TopCornerRow(
                snapshot: snapshot,
                playback: playback,
                onClose: onClose,
                onOpenAudioFx: onOpenAudioFx,
                onOpenMiniPlayer: onOpenMiniPlayer,
              ),
              const Spacer(),
              _BottomCornerRow(
                stage: stage,
                colors: colors,
                hasTranslation: hasTranslation,
                hasRomanization: hasRomanization,
                showTranslation: showTranslation,
                showRomanization: showRomanization,
                lyricFontSize: lyricFontSize,
                onSelectStage: onSelectStage,
                onToggleTranslation: onToggleTranslation,
                onToggleRomanization: onToggleRomanization,
                onFontSizeChanged: onFontSizeChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClearPill extends StatelessWidget {
  const _ClearPill({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(999),
      variant: LiquidGlassVariant.clear,
      tier: LiquidGlassRenderTier.matte,
      brightBackdropGuard: true,
      showShadow: false,
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: child,
    );
  }
}

class _TopCornerRow extends StatelessWidget {
  const _TopCornerRow({
    required this.snapshot,
    required this.playback,
    required this.onClose,
    this.onOpenAudioFx,
    this.onOpenMiniPlayer,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final VoidCallback onClose;
  final VoidCallback? onOpenAudioFx;
  final VoidCallback? onOpenMiniPlayer;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        _ClearPill(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              LiquidIconButton(
                icon: Icons.close_rounded,
                tooltip: '退出沉浸播放 (Esc)',
                size: 30,
                iconSize: 18,
                variant: LiquidGlassVariant.clear,
                onPressed: onClose,
              ),
              if (onOpenMiniPlayer != null) ...<Widget>[
                Container(
                  width: 1,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  color: Colors.white.withValues(alpha: 0.20),
                ),
                LiquidIconButton(
                  icon: Icons.picture_in_picture_alt_rounded,
                  tooltip: 'MiniPlayer',
                  size: 30,
                  iconSize: 16,
                  variant: LiquidGlassVariant.clear,
                  onPressed: onOpenMiniPlayer,
                ),
              ],
            ],
          ),
        ),
        const Spacer(),
        _ClearPill(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              LiquidIconButton(
                icon: Icons.tune_rounded,
                tooltip: '均衡器与音效',
                size: 30,
                iconSize: 17,
                variant: LiquidGlassVariant.clear,
                onPressed: onOpenAudioFx,
              ),
              Container(
                width: 1,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: Colors.white.withValues(alpha: 0.20),
              ),
              _InlineVolumeControl(snapshot: snapshot, playback: playback),
            ],
          ),
        ),
      ],
    );
  }
}

class _InlineVolumeControl extends StatelessWidget {
  const _InlineVolumeControl({required this.snapshot, required this.playback});

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;

  @override
  Widget build(BuildContext context) {
    final vol = snapshot.volumePercent.clamp(0, 100);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LiquidIconButton(
          icon: vol == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          tooltip: '音量 $vol%',
          size: 28,
          iconSize: 16,
          variant: LiquidGlassVariant.clear,
          onPressed: () {
            final next = vol == 0 ? 80 : 0;
            playback.dispatch(SetVolumeCommand(volumePercent: next));
          },
        ),
        SizedBox(
          width: 76,
          height: 20,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
              overlayShape: SliderComponentShape.noOverlay,
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: vol / 100.0,
              onChanged: (v) => playback.dispatch(
                SetVolumeCommand(volumePercent: (v * 100).round()),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomCornerRow extends StatefulWidget {
  const _BottomCornerRow({
    required this.stage,
    required this.colors,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.showTranslation,
    required this.showRomanization,
    required this.lyricFontSize,
    required this.onSelectStage,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    required this.onFontSizeChanged,
  });

  final ImmersivePlayerStage stage;
  final LiquidColors colors;
  final bool hasTranslation;
  final bool hasRomanization;
  final bool showTranslation;
  final bool showRomanization;
  final double lyricFontSize;
  final ValueChanged<ImmersivePlayerStage> onSelectStage;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleRomanization;
  final ValueChanged<double> onFontSizeChanged;

  @override
  State<_BottomCornerRow> createState() => _BottomCornerRowState();
}

class _BottomCornerRowState extends State<_BottomCornerRow> {
  bool _menuOpen = false;

  @override
  Widget build(BuildContext context) {
    final hasAnySub = widget.hasTranslation || widget.hasRomanization;
    final activeSub =
        (widget.hasTranslation && widget.showTranslation) ||
        (widget.hasRomanization && widget.showRomanization);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        const Spacer(),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_menuOpen)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LyricsOptionsPopover(
                  hasTranslation: widget.hasTranslation,
                  hasRomanization: widget.hasRomanization,
                  showTranslation: widget.showTranslation,
                  showRomanization: widget.showRomanization,
                  fontSize: widget.lyricFontSize,
                  colors: widget.colors,
                  onToggleTranslation: widget.onToggleTranslation,
                  onToggleRomanization: widget.onToggleRomanization,
                  onSelectFontSize: widget.onFontSizeChanged,
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _TranslateBadgeButton(
                  hasAnySub: hasAnySub,
                  active: activeSub,
                  accent: widget.colors.accent,
                  onTap: () => setState(() => _menuOpen = !_menuOpen),
                ),
                const SizedBox(width: 8),
                _StageSegmentCapsule(
                  stage: widget.stage,
                  onSelectStage: widget.onSelectStage,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _TranslateBadgeButton extends StatelessWidget {
  const _TranslateBadgeButton({
    required this.hasAnySub,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final bool hasAnySub;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = !hasAnySub
        ? Colors.white.withValues(alpha: 0.42)
        : (active ? accent : Colors.white);

    return Tooltip(
      message: hasAnySub ? '翻译 / 音译与字号 (A/文)' : '歌词字号 (暂无译文)',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: _ClearPill(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: Text(
              'A/文',
              style: LiquidTypography.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StageSegmentCapsule extends StatelessWidget {
  const _StageSegmentCapsule({
    required this.stage,
    required this.onSelectStage,
  });

  final ImmersivePlayerStage stage;
  final ValueChanged<ImmersivePlayerStage> onSelectStage;

  @override
  Widget build(BuildContext context) {
    return _ClearPill(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SegmentChip(
            label: '歌词',
            selected: stage == ImmersivePlayerStage.lyrics,
            onTap: () => onSelectStage(
              stage == ImmersivePlayerStage.lyrics
                  ? ImmersivePlayerStage.cover
                  : ImmersivePlayerStage.lyrics,
            ),
          ),
          const SizedBox(width: 2),
          _SegmentChip(
            label: '队列',
            selected: stage == ImmersivePlayerStage.queue,
            onTap: () => onSelectStage(
              stage == ImmersivePlayerStage.queue
                  ? ImmersivePlayerStage.cover
                  : ImmersivePlayerStage.queue,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.24)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: LiquidTypography.caption.copyWith(
              color: selected
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.72),
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
