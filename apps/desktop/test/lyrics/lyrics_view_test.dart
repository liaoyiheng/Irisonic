import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/lyrics/lyric_line_tile.dart';
import 'package:irisonic_desktop/features/lyrics/lyric_parser.dart';
import 'package:irisonic_desktop/features/lyrics/lyrics_view.dart';
import 'package:irisonic_desktop/features/lyrics/timed_lyric_painter.dart';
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
[00:01.00]第一句
[00:05.00]第二句
[00:10.00]第三句
''',
      ),
    );
  }

  testWidgets('tapping a lyric line dispatches SeekCommand with its timeMs', (
    tester,
  ) async {
    final playback = InMemoryPlaybackCommands(
      initial: const PlaybackSnapshot(durationMs: 30000, positionMs: 1200),
    );
    addTearDown(playback.dispose);

    final timeline = buildSampleTimeline();

    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: LyricsView(
              timeline: timeline,
              playback: playback,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tiles = find.byType(LyricLineTile);
    expect(tiles, findsNWidgets(3));

    await tester.tap(tiles.at(1));
    await tester.pump();

    expect(playback.snapshot.value.positionMs, 5000);
  });

  testWidgets(
    'position ticks within active line do not rebuild list or repaint inactive lines',
    (tester) async {
      final playback = InMemoryPlaybackCommands(
        initial: const PlaybackSnapshot(durationMs: 30000, positionMs: 1100),
      );
      addTearDown(playback.dispose);

      final positionNotifier = ValueNotifier<int>(1100);
      addTearDown(positionNotifier.dispose);

      final timeline = buildSampleTimeline();

      await tester.pumpWidget(
        MaterialApp(
          theme: IrisonicTheme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 600,
              child: LyricsView(
                timeline: timeline,
                playback: playback,
                positionListenable: positionNotifier,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tileElements = tester.elementList(find.byType(LyricLineTile)).toList();
      expect(tileElements.length, 3);

      final timedTextFinders = find.descendant(
        of: find.byType(LyricsView),
        matching: find.byType(TimedLyricText),
      );
      final customPaints = timedTextFinders
          .evaluate()
          .map(
            (e) => tester
                .renderObject<RenderCustomPaint>(
                  find.descendant(
                    of: find.byWidget(e.widget),
                    matching: find.byType(CustomPaint),
                  ),
                ),
          )
          .toList();
      expect(customPaints.length, 3);

      // Advance position within line 0 (1100 -> 1400ms): active line stays index 0.
      positionNotifier.value = 1400;

      // No LyricLineTile widget should be marked dirty for rebuild.
      for (final element in tileElements) {
        expect(element.dirty, isFalse);
      }
      // Only the active line's CustomPaint should be marked needing paint.
      expect(customPaints[0].debugNeedsPaint, isTrue);
      expect(customPaints[1].debugNeedsPaint, isFalse);
      expect(customPaints[2].debugNeedsPaint, isFalse);

      await tester.pump();

      // Same check via playback snapshot SeekCommand within line 0.
      await playback.dispatch(const SeekCommand(positionMs: 1800));
      for (final element in tileElements) {
        expect(element.dirty, isFalse);
      }
    },
  );
}
