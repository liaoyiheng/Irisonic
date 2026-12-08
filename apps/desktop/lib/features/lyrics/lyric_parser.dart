import 'package:flutter/foundation.dart';

import '../../core/model/catalog_models.dart';

/// Immutable parsed lyric timeline with binary-search lookup.
@immutable
class LyricTimeline {
  const LyricTimeline({
    this.lines = const <LyricLine>[],
    this.offsetMs = 0,
  });

  static const LyricTimeline empty = LyricTimeline();

  final List<LyricLine> lines;
  final int offsetMs;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  bool get hasTranslation =>
      lines.any((line) => (line.translation ?? '').trim().isNotEmpty);

  bool get hasRomanization =>
      lines.any((line) => (line.romaji ?? '').trim().isNotEmpty);

  /// Returns the index of the active line at [positionMs], or `-1` if before
  /// the first line or empty.
  int lineIndexAt(int positionMs, {int leadMs = 0}) {
    if (lines.isEmpty) return -1;
    final target = positionMs + leadMs;
    var lo = 0;
    var hi = lines.length - 1;
    var ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >>> 1;
      if (lines[mid].timeMs <= target) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }
}

/// Pure parser for LRC, translation (`tlyric`), romanization (`rlyric`),
/// and LX word-timed (`lxlyric`) tracks.
abstract final class LyricParser {
  static const int _mergeToleranceMs = 600;
  static const int _dedupeToleranceMs = 200;
  static const int _creditMaxLineIndex = 12;
  static const int _creditMaxLength = 48;
  static const int _creditLateMaxLength = 26;

  static final RegExp _lineTagRegex = RegExp(
    r'\[(\d{1,3}:[0-5]\d(?:[.:]\d{1,3})?|\d+,\d+)\]',
  );
  static final RegExp _wordTagRegex = RegExp(
    r'<(\d{1,3}:[0-5]\d(?:[.:]\d{1,3})?|\d+,\d+(?:,\d+)?)>',
  );
  static final RegExp _clockRegex = RegExp(
    r'^(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?$',
  );
  static final RegExp _offsetRegex = RegExp(
    r'^\s*\[offset\s*:\s*([+-]?\d+)\s*\]\s*$',
    caseSensitive: false,
  );
  static final RegExp _anyMetaTagRegex = RegExp(r'^\[[a-zA-Z]+:[^\]]*\]$');
  static final RegExp _creditRegex = RegExp(
    r'^(作词|作曲|词曲|编曲|配唱制作人|制作人|制作|词|曲|演唱|原唱|歌手|混音师|混音|母带|录音室|录音|吉他|贝斯|鼓|键盘|钢琴|弦乐编写|弦乐|和声编写|和声|和音|配唱|统筹|监制|企划|出品|发行|版权|OP/SP|OP|SP)\s*[:：]',
    caseSensitive: false,
  );

  /// Parses [data] into a sorted, immutable [LyricTimeline].
  static LyricTimeline parse(LyricData data) {
    final timedParsed = _parseTrack(data.lxlyric);
    final plainParsed = _parseTrack(data.lyric);
    final primaryOffset = timedParsed.lines.isNotEmpty
        ? timedParsed.offsetMs
        : plainParsed.offsetMs;

    final primary = _mergePrimaryLines(timedParsed.lines, plainParsed.lines);
    if (primary.isEmpty) {
      return LyricTimeline(lines: const <LyricLine>[], offsetMs: primaryOffset);
    }

    final translations = _parseTrack(data.tlyric).lines;
    final romaji = _parseTrack(data.rlyric).lines;
    final result = List<LyricLine>.generate(primary.length, (index) {
      final line = primary[index];
      final nextTime = index + 1 < primary.length
          ? primary[index + 1].timeMs
          : null;
      final tr = _findNearestText(translations, line.timeMs);
      final rm = _findNearestText(romaji, line.timeMs);
      return LyricLine(
        timeMs: line.timeMs,
        text: line.text,
        translation: tr == line.text ? null : tr,
        romaji: rm == line.text ? null : rm,
        words: _parseWords(line, nextTime),
      );
    }, growable: false);

    return LyricTimeline(
      lines: List<LyricLine>.unmodifiable(result),
      offsetMs: primaryOffset,
    );
  }

  /// Convenience helper to parse a single LRC string.
  static LyricTimeline parseLrc(String raw) =>
      parse(LyricData(lyric: raw));

  /// Returns true if the line at [index] with [text] represents song credits.
  static bool isCreditLine(int index, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final maxLen = index <= _creditMaxLineIndex
        ? _creditMaxLength
        : _creditLateMaxLength;
    return trimmed.length <= maxLen && _creditRegex.hasMatch(trimmed);
  }

  static _ParsedTrack _parseTrack(String raw) {
    if (raw.trim().isEmpty) {
      return const _ParsedTrack(lines: <_TimedLine>[], offsetMs: 0);
    }
    final offsetMs = _extractOffsetMs(raw);
    final parsed = <_TimedLine>[];

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final matches = _lineTagRegex.allMatches(rawLine).toList(growable: false);
      if (matches.isEmpty) continue;

      final body = rawLine.replaceAll(_lineTagRegex, '').trim();
      final text = body.replaceAll(_wordTagRegex, '').trim();
      if (text.isEmpty || _anyMetaTagRegex.hasMatch(text)) continue;

      for (final match in matches) {
        final timing = _parseLineTag(match.group(1)!, offsetMs);
        if (timing == null) continue;
        parsed.add(_TimedLine(
          timeMs: timing.startMs,
          endMs: timing.endMs,
          body: body,
          text: text,
        ));
      }
    }

    parsed.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return _ParsedTrack(lines: parsed, offsetMs: offsetMs);
  }

  static int _extractOffsetMs(String raw) {
    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final match = _offsetRegex.firstMatch(rawLine);
      if (match != null) {
        return int.tryParse(match.group(1)!) ?? 0;
      }
    }
    return 0;
  }

  static List<_TimedLine> _mergePrimaryLines(
    List<_TimedLine> timed,
    List<_TimedLine> plain,
  ) {
    if (timed.isEmpty) return plain;
    if (plain.isEmpty) return timed;

    final filteredPlain = plain.where((candidate) {
      return !timed.any((timedLine) {
        if (timedLine.timeMs == candidate.timeMs) return true;
        final diff = (timedLine.timeMs - candidate.timeMs).abs();
        return diff <= _dedupeToleranceMs &&
            timedLine.text.toLowerCase() == candidate.text.toLowerCase();
      });
    });

    final merged = <_TimedLine>[...timed, ...filteredPlain];
    merged.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return merged;
  }

  static _LineTiming? _parseLineTag(String token, int offsetMs) {
    final clockMs = _parseClockMs(token);
    if (clockMs != null) {
      final shifted = (clockMs - offsetMs).clamp(0, 1 << 50);
      return _LineTiming(startMs: shifted);
    }
    final parts = token.split(',');
    if (parts.length != 2) return null;
    final start = int.tryParse(parts[0]);
    final duration = int.tryParse(parts[1]);
    if (start == null || duration == null || duration < 0) return null;
    final shifted = (start - offsetMs).clamp(0, 1 << 50);
    return _LineTiming(startMs: shifted, endMs: shifted + duration);
  }

  static List<LyricWord> _parseWords(_TimedLine line, int? nextLineMs) {
    final matches = _wordTagRegex.allMatches(line.body).toList(growable: false);
    if (matches.isEmpty) return const <LyricWord>[];

    final timings = <_WordTiming>[];
    for (final match in matches) {
      final parsed = _parseWordTiming(match.group(1)!, line.timeMs);
      if (parsed == null) return const <LyricWord>[];
      timings.add(parsed);
    }

    final words = <LyricWord>[];
    final prefix = line.body.substring(0, matches.first.start).trimLeft();
    if (prefix.isNotEmpty) {
      final prefixDur = (timings.first.startMs - line.timeMs).clamp(0, 1 << 50);
      words.add(LyricWord(
        startMs: line.timeMs,
        durationMs: prefixDur,
        text: prefix,
      ));
    }

    for (var i = 0; i < matches.length; i++) {
      final startOffset = matches[i].end;
      final endOffset = i + 1 < matches.length
          ? matches[i + 1].start
          : line.body.length;
      final wordText = line.body.substring(startOffset, endOffset);
      if (wordText.isEmpty) continue;

      final timing = timings[i];
      final inferredEnd = i + 1 < timings.length
          ? timings[i + 1].startMs
          : (line.endMs ?? nextLineMs ?? timing.startMs);
      final duration = timing.durationMs ??
          (inferredEnd - timing.startMs).clamp(0, 1 << 50);

      words.add(LyricWord(
        startMs: timing.startMs,
        durationMs: duration,
        text: wordText,
      ));
    }

    return List<LyricWord>.unmodifiable(words);
  }

  static _WordTiming? _parseWordTiming(String token, int lineStartMs) {
    final clockMs = _parseClockMs(token);
    if (clockMs != null) {
      return _WordTiming(startMs: clockMs);
    }
    final parts = token.split(',');
    if (parts.length < 2) return null;
    final offset = int.tryParse(parts[0]);
    final duration = int.tryParse(parts[1]);
    if (offset == null || duration == null || offset < 0 || duration < 0) {
      return null;
    }
    return _WordTiming(startMs: lineStartMs + offset, durationMs: duration);
  }

  static int? _parseClockMs(String token) {
    final match = _clockRegex.firstMatch(token);
    if (match == null) return null;
    final minutes = int.tryParse(match.group(1)!);
    final seconds = int.tryParse(match.group(2)!);
    if (minutes == null || seconds == null) return null;
    final rawFrac = match.group(3);
    final millis = rawFrac == null
        ? 0
        : int.tryParse(rawFrac.padRight(3, '0')) ?? 0;
    return minutes * 60000 + seconds * 1000 + millis;
  }

  static String? _findNearestText(List<_TimedLine> sorted, int targetMs) {
    if (sorted.isEmpty) return null;
    var lo = 0;
    var hi = sorted.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      if (sorted[mid].timeMs < targetMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    String? best;
    var bestDiff = _mergeToleranceMs + 1;
    for (var i = (lo - 1).clamp(0, sorted.length - 1);
        i <= (lo + 1).clamp(0, sorted.length - 1);
        i++) {
      final diff = (sorted[i].timeMs - targetMs).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = sorted[i].text;
      }
    }
    return best;
  }
}

class _ParsedTrack {
  const _ParsedTrack({required this.lines, required this.offsetMs});
  final List<_TimedLine> lines;
  final int offsetMs;
}

class _TimedLine {
  const _TimedLine({
    required this.timeMs,
    required this.endMs,
    required this.body,
    required this.text,
  });

  final int timeMs;
  final int? endMs;
  final String body;
  final String text;
}

class _LineTiming {
  const _LineTiming({required this.startMs, this.endMs});
  final int startMs;
  final int? endMs;
}

class _WordTiming {
  const _WordTiming({required this.startMs, this.durationMs});
  final int startMs;
  final int? durationMs;
}
