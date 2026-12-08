import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/features/lyrics/lyric_parser.dart';

void main() {
  group('LyricParser', () {
    test('parses multi-timestamp LRC lines and sorts chronologically', () {
      const raw = '''
[ti:Test Song]
[ar:Test Artist]
[00:05.00][00:25.50]Chorus line
[00:12.345]Verse line
''';

      final timeline = LyricParser.parseLrc(raw);

      expect(timeline.lines.length, 3);
      expect(timeline.lines[0].timeMs, 5000);
      expect(timeline.lines[0].text, 'Chorus line');
      expect(timeline.lines[1].timeMs, 12345);
      expect(timeline.lines[1].text, 'Verse line');
      expect(timeline.lines[2].timeMs, 25500);
      expect(timeline.lines[2].text, 'Chorus line');
    });

    test('applies positive and negative offset tags clamped at zero', () {
      const positiveOffset = '''
[offset:500]
[00:00.30]Too early
[00:10.00]Shifted earlier
''';
      final posTimeline = LyricParser.parseLrc(positiveOffset);
      expect(posTimeline.offsetMs, 500);
      expect(posTimeline.lines[0].timeMs, 0);
      expect(posTimeline.lines[1].timeMs, 9500);

      const negativeOffset = '''
[offset:-400]
[00:10.00]Shifted later
''';
      final negTimeline = LyricParser.parseLrc(negativeOffset);
      expect(negTimeline.offsetMs, -400);
      expect(negTimeline.lines[0].timeMs, 10400);
    });

    test('merges tlyric and rlyric by nearest timestamp within tolerance', () {
      const data = LyricData(
        lyric: '''
[00:10.00]Hello world
[00:20.00]Same text
[00:30.00]Unmatched line
''',
        tlyric: '''
[00:10.15]你好世界
[00:20.00]Same text
[00:35.00]Too far away
''',
        rlyric: '''
[00:09.85]ha lou
''',
      );

      final timeline = LyricParser.parse(data);

      expect(timeline.lines.length, 3);
      expect(timeline.lines[0].translation, '你好世界');
      expect(timeline.lines[0].romaji, 'ha lou');
      // Identical translation text is omitted.
      expect(timeline.lines[1].translation, isNull);
      expect(timeline.lines[2].translation, isNull);
    });

    test('parses lxlyric word-level <offset,duration> into LyricWords', () {
      const data = LyricData(
        lyric: '[00:10.00]Hello world\n[00:20.00]Plain fallback',
        lxlyric: '[00:10.00]Pre <0,300>Hel<300,450>lo',
      );

      final timeline = LyricParser.parse(data);

      expect(timeline.lines.length, 2);
      final first = timeline.lines[0];
      expect(first.timeMs, 10000);
      expect(first.text, 'Pre Hello');
      expect(first.words.length, 3);
      expect(first.words[0].text, 'Pre ');
      expect(first.words[0].startMs, 10000);
      expect(first.words[1].text, 'Hel');
      expect(first.words[1].startMs, 10000);
      expect(first.words[1].durationMs, 300);
      expect(first.words[2].text, 'lo');
      expect(first.words[2].startMs, 10300);
      expect(first.words[2].durationMs, 450);

      expect(timeline.lines[1].text, 'Plain fallback');
      expect(timeline.lines[1].words, isEmpty);
    });

    test('lineIndexAt performs exact binary search across boundaries', () {
      final empty = LyricParser.parseLrc('');
      expect(empty.lineIndexAt(0), -1);

      const raw = '''
[00:05.00]Line 0
[00:10.00]Line 1
[00:20.00]Line 2
''';
      final timeline = LyricParser.parseLrc(raw);

      expect(timeline.lineIndexAt(0), -1);
      expect(timeline.lineIndexAt(4999), -1);
      expect(timeline.lineIndexAt(5000), 0);
      expect(timeline.lineIndexAt(9999), 0);
      expect(timeline.lineIndexAt(10000), 1);
      expect(timeline.lineIndexAt(19999), 1);
      expect(timeline.lineIndexAt(20000), 2);
      expect(timeline.lineIndexAt(999999), 2);
    });

    test('ignores malformed lines and metadata tags without throwing', () {
      const raw = '''
not a lyric line
[invalid:tag]
[99:99.99]Bad seconds
[abc:def]Bad numbers
[00:10.00]
[00:12.00][al:Some Album]
[00:15.00]Valid line
''';

      final timeline = LyricParser.parseLrc(raw);

      expect(timeline.lines.length, 1);
      expect(timeline.lines.single.timeMs, 15000);
      expect(timeline.lines.single.text, 'Valid line');
    });
  });
}
