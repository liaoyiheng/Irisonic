import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/glass/liquid_glass_surface.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/desktop_lyrics/desktop_lyrics_window.dart';
import 'package:irisonic_desktop/features/lyrics/lyric_parser.dart';
import 'package:irisonic_desktop/features/lyrics/lyrics_view.dart';
import 'package:irisonic_desktop/features/lyrics/timed_lyric_painter.dart';
import 'package:irisonic_desktop/features/mini_player/floating_window_models.dart';
import 'package:irisonic_desktop/features/mini_player/mini_player_window.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  LyricTimeline buildSampleTimeline() {
    return LyricParser.parse(
      const LyricData(
        lxlyric: '''
[00:01.00]<0,500>First <500,800>line
[00:05.00]<0,500>Second <500,800>line
[00:10.00]<0,500>Third <500,800>line
''',
        tlyric: '''
[00:01.00]第一句翻译
[00:05.00]第二句翻译
[00:10.00]第三句翻译
''',
      ),
    );
  }

  FloatingPlaybackViewModel buildSampleViewModel({
    bool isPlaying = true,
    int positionMs = 1300,
  }) {
    return FloatingPlaybackViewModel(
      title: 'Night Drive',
      artist: 'Irisonic Trio',
      isPlaying: isPlaying,
      positionMs: positionMs,
      durationMs: 180000,
      volumePercent: 72,
      timeline: buildSampleTimeline(),
      currentIndex: 0,
      queueItems: const <FloatingQueueItem>[
        FloatingQueueItem(
          id: 't1',
          title: 'Night Drive',
          artist: 'Irisonic Trio',
        ),
        FloatingQueueItem(
          id: 't2',
          title: 'Glass Horizon',
          artist: 'Solar Echo',
        ),
      ],
    );
  }

  Widget wrapHost(Widget child, {required Size size}) {
    return MaterialApp(
      theme: IrisonicTheme.dark(),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: SizedBox(width: size.width, height: size.height, child: child),
        ),
      ),
    );
  }

  Future<void> pumpMotion(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('MiniPlayerWindow', () {
    testWidgets(
      'switches across expanded, fullCover, and compact modes requesting exact target sizes',
      (tester) async {
        final requestedSizes = <Size>[];
        final modes = <MiniPlayerMode>[];

        await tester.pumpWidget(
          wrapHost(
            MiniPlayerWindow(
              viewModel: buildSampleViewModel(),
              glassTier: LiquidGlassRenderTier.matte,
              actions: FloatingWindowActions(
                onRequestWindowSize: requestedSizes.add,
              ),
              onModeChanged: modes.add,
            ),
            size: MiniPlayerMode.expanded.targetSize,
          ),
        );
        await pumpMotion(tester);

        expect(find.byType(LyricsView), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerKeys.modeSwitch));
        await pumpMotion(tester);
        expect(requestedSizes, <Size>[const Size(300, 360)]);
        expect(modes, <MiniPlayerMode>[MiniPlayerMode.fullCover]);
        expect(find.byKey(MiniPlayerKeys.fullCoverArea), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerKeys.modeSwitch));
        await pumpMotion(tester);
        expect(requestedSizes, <Size>[
          const Size(300, 360),
          const Size(360, 64),
        ]);
        expect(modes, <MiniPlayerMode>[
          MiniPlayerMode.fullCover,
          MiniPlayerMode.compact,
        ]);
        expect(find.byKey(MiniPlayerKeys.compactStrip), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerKeys.expandButton));
        await pumpMotion(tester);
        expect(requestedSizes, <Size>[
          const Size(300, 360),
          const Size(360, 64),
          const Size(300, 560),
        ]);
        expect(modes.last, MiniPlayerMode.expanded);
        expect(find.byType(LyricsView), findsOneWidget);
      },
    );

    testWidgets(
      'hovering top bar morphs toolbar, toggles lyrics/queue tabs, and fires actions',
      (tester) async {
        var playPauseCount = 0;
        var nextCount = 0;
        var prevCount = 0;
        int? selectedQueueIndex;
        bool? alwaysOnTopState;
        var restoreCount = 0;
        var closeCount = 0;

        await tester.pumpWidget(
          wrapHost(
            MiniPlayerWindow(
              viewModel: buildSampleViewModel(),
              glassTier: LiquidGlassRenderTier.matte,
              actions: FloatingWindowActions(
                onTogglePlayPause: () => playPauseCount++,
                onNext: () => nextCount++,
                onPrevious: () => prevCount++,
                onSelectQueueIndex: (index) => selectedQueueIndex = index,
                onToggleAlwaysOnTop: (value) => alwaysOnTopState = value,
                onRestorePrimary: () => restoreCount++,
                onCloseWindow: () => closeCount++,
              ),
            ),
            size: MiniPlayerMode.expanded.targetSize,
          ),
        );
        await pumpMotion(tester);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(tester.getCenter(find.byKey(MiniPlayerKeys.topBar)));
        await pumpMotion(tester);

        expect(find.byKey(MiniPlayerKeys.lyricsTab), findsOneWidget);
        expect(find.byKey(MiniPlayerKeys.queueTab), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerKeys.queueTab));
        await pumpMotion(tester);

        expect(find.byType(ReorderableListView), findsOneWidget);
        expect(find.text('Glass Horizon'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        await tester.tap(find.text('Glass Horizon'));
        await tester.pump();
        expect(selectedQueueIndex, 1);

        await tester.tap(find.byKey(MiniPlayerKeys.lyricsTab));
        await pumpMotion(tester);
        expect(find.byType(LyricsView), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerKeys.pinButton));
        await tester.tap(find.byKey(MiniPlayerKeys.restoreButton));
        await tester.tap(find.byKey(MiniPlayerKeys.closeButton));
        await tester.tap(find.byKey(MiniPlayerKeys.previous));
        await tester.tap(find.byKey(MiniPlayerKeys.playPause));
        await tester.tap(find.byKey(MiniPlayerKeys.next));
        await tester.pump();

        expect(alwaysOnTopState, isFalse);
        expect(restoreCount, 1);
        expect(closeCount, 1);
        expect(prevCount, 1);
        expect(playPauseCount, 1);
        expect(nextCount, 1);
      },
    );

    testWidgets(
      'compact strip reveals hover transport controls and dispatches playback callbacks',
      (tester) async {
        var playPauseCount = 0;
        var nextCount = 0;
        var prevCount = 0;

        await tester.pumpWidget(
          wrapHost(
            MiniPlayerWindow(
              viewModel: buildSampleViewModel(),
              initialMode: MiniPlayerMode.compact,
              glassTier: LiquidGlassRenderTier.matte,
              actions: FloatingWindowActions(
                onTogglePlayPause: () => playPauseCount++,
                onNext: () => nextCount++,
                onPrevious: () => prevCount++,
              ),
            ),
            size: MiniPlayerMode.compact.targetSize,
          ),
        );
        await pumpMotion(tester);

        expect(find.byKey(MiniPlayerKeys.playPause), findsNothing);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(
          tester.getCenter(find.byKey(MiniPlayerKeys.compactStrip)),
        );
        await pumpMotion(tester);

        await tester.tap(find.byKey(MiniPlayerKeys.previous));
        await tester.tap(find.byKey(MiniPlayerKeys.playPause));
        await tester.tap(find.byKey(MiniPlayerKeys.next));
        await tester.pump();

        expect(prevCount, 1);
        expect(playPauseCount, 1);
        expect(nextCount, 1);
      },
    );
  });

  group('DesktopLyricsWindow', () {
    testWidgets(
      'renders active TimedLyricText, clamps font size 20-48, and cycles presets, alignment, and layouts',
      (tester) async {
        DesktopLyricsStyle latestStyle = DesktopLyricsStyle.fromPreset(
          DesktopLyricsPreset.appleWhite,
          fontSize: 22.0,
        );

        await tester.pumpWidget(
          wrapHost(
            DesktopLyricsWindow(
              viewModel: buildSampleViewModel(positionMs: 1300),
              initialStyle: latestStyle,
              glassTier: LiquidGlassRenderTier.matte,
              onStyleChanged: (style) => latestStyle = style,
            ),
            size: const Size(640, 150),
          ),
        );
        await pumpMotion(tester);

        expect(find.byType(TimedLyricText), findsOneWidget);
        expect(find.text('第一句翻译'), findsWidgets);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(tester.getCenter(find.byType(DesktopLyricsWindow)));
        await pumpMotion(tester);

        expect(find.byKey(DesktopLyricsWindow.toolbarKey), findsOneWidget);

        // Decrease past lower bound (22 -> 20 -> stays 20).
        await tester.tap(find.byKey(DesktopLyricsWindow.fontDecreaseKey));
        await tester.tap(find.byKey(DesktopLyricsWindow.fontDecreaseKey));
        await tester.pump();
        expect(latestStyle.fontSize, DesktopLyricsStyle.minFontSize);

        // Increase past upper bound (20 + 16*2 = 52 -> clamped to 48).
        for (var i = 0; i < 16; i++) {
          await tester.tap(find.byKey(DesktopLyricsWindow.fontIncreaseKey));
        }
        await tester.pump();
        expect(latestStyle.fontSize, DesktopLyricsStyle.maxFontSize);

        // Cycle color preset: appleWhite -> themeRed -> neonCyan -> warmGold.
        await tester.tap(find.byKey(DesktopLyricsWindow.presetCycleKey));
        await tester.pump();
        expect(latestStyle.sungColor, DesktopLyricsPreset.themeRed.sungColor);

        await tester.tap(find.byKey(DesktopLyricsWindow.presetCycleKey));
        await tester.pump();
        expect(latestStyle.sungColor, DesktopLyricsPreset.neonCyan.sungColor);

        await tester.tap(find.byKey(DesktopLyricsWindow.presetCycleKey));
        await tester.pump();
        expect(latestStyle.sungColor, DesktopLyricsPreset.warmGold.sungColor);

        // Cycle alignment: center -> right -> left.
        await tester.tap(find.byKey(DesktopLyricsWindow.alignCycleKey));
        await tester.pump();
        expect(latestStyle.textAlign, TextAlign.right);

        await tester.tap(find.byKey(DesktopLyricsWindow.alignCycleKey));
        await tester.pump();
        expect(latestStyle.textAlign, TextAlign.left);

        // Cycle layout: mainWithTranslation -> singleLine -> dualAlternating.
        await tester.tap(find.byKey(DesktopLyricsWindow.layoutCycleKey));
        await tester.pump();
        expect(latestStyle.layout, DesktopLyricsLayout.singleLine);
        expect(find.text('第一句翻译'), findsNothing);

        await tester.tap(find.byKey(DesktopLyricsWindow.layoutCycleKey));
        await tester.pump();
        expect(latestStyle.layout, DesktopLyricsLayout.dualAlternating);
        expect(find.byType(TimedLyricText), findsNWidgets(2));
      },
    );

    testWidgets(
      'lock and unlock toggles click-through callback, hides toolbar, and exposes 24x24 unlock hotspot',
      (tester) async {
        final clickThroughEvents = <bool>[];
        var dragStarts = 0;

        await tester.pumpWidget(
          wrapHost(
            DesktopLyricsWindow(
              viewModel: buildSampleViewModel(positionMs: 5200),
              glassTier: LiquidGlassRenderTier.matte,
              actions: FloatingWindowActions(
                onToggleClickThrough: clickThroughEvents.add,
                onStartWindowDrag: () => dragStarts++,
              ),
            ),
            size: const Size(640, 150),
          ),
        );
        await pumpMotion(tester);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(tester.getCenter(find.byType(DesktopLyricsWindow)));
        await pumpMotion(tester);

        // Drag works in unlocked mode.
        await tester.drag(
          find.byType(TimedLyricText).first,
          const Offset(30, 0),
        );
        await tester.pump();
        expect(dragStarts, greaterThanOrEqualTo(1));

        // Lock desktop lyrics.
        await tester.tap(find.byKey(DesktopLyricsWindow.lockToggleKey));
        await pumpMotion(tester);

        expect(clickThroughEvents, <bool>[true]);
        expect(find.byKey(DesktopLyricsWindow.toolbarKey), findsNothing);
        final hotspot = find.byKey(DesktopLyricsWindow.unlockHotspotKey);
        expect(hotspot, findsOneWidget);
        expect(tester.getSize(hotspot), const Size(24, 24));

        // Drag is disabled while locked.
        final dragCountBeforeLockedDrag = dragStarts;
        await tester.drag(
          find.byType(TimedLyricText).first,
          const Offset(30, 0),
        );
        await tester.pump();
        expect(dragStarts, dragCountBeforeLockedDrag);

        // Unlock via hotspot.
        await tester.tap(hotspot);
        await pumpMotion(tester);
        expect(clickThroughEvents, <bool>[true, false]);
        expect(hotspot, findsNothing);
      },
    );
  });
}
