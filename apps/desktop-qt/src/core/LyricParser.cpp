#include "core/LyricParser.h"

#include <QRegularExpression>

#include <algorithm>
#include <cmath>
#include <optional>

namespace irisonic {

namespace {

constexpr int kAlignToleranceMs = 300;
constexpr int kDedupeToleranceMs = 200;
constexpr int kDefaultLastLineDurationMs = 4000;

struct RawTimedLine {
  int timeMs = 0;
  int durationMs = 0;
  QString rawBody;
  QString plainText;
  QVector<LyricWord> words;
};

struct ParsedTrack {
  QVector<RawTimedLine> lines;
  int offsetMs = 0;
};

std::optional<int> parseClockMs(const QString& token) {
  static const QRegularExpression kClockRe(
      QStringLiteral(R"(^(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?$)"));
  const QRegularExpressionMatch m = kClockRe.match(token.trimmed());
  if (!m.hasMatch()) {
    return std::nullopt;
  }
  bool okMin = false;
  bool okSec = false;
  const int minutes = m.captured(1).toInt(&okMin);
  const int seconds = m.captured(2).toInt(&okSec);
  if (!okMin || !okSec) {
    return std::nullopt;
  }
  int millis = 0;
  const QString frac = m.captured(3);
  if (!frac.isEmpty()) {
    QString padded = frac;
    while (padded.size() < 3) {
      padded.append(QLatin1Char('0'));
    }
    millis = padded.left(3).toInt();
  }
  return minutes * 60000 + seconds * 1000 + millis;
}

struct LineTiming {
  int startMs = 0;
  int durationMs = 0;
};

std::optional<LineTiming> parseLineTiming(const QString& token, int offsetMs) {
  if (const auto clock = parseClockMs(token); clock.has_value()) {
    return LineTiming{std::max(0, *clock - offsetMs), 0};
  }
  const QStringList parts = token.split(QLatin1Char(','));
  if (parts.size() != 2) {
    return std::nullopt;
  }
  bool okStart = false;
  bool okDur = false;
  const int start = parts[0].toInt(&okStart);
  const int dur = parts[1].toInt(&okDur);
  if (!okStart || !okDur || start < 0 || dur < 0) {
    return std::nullopt;
  }
  return LineTiming{std::max(0, start - offsetMs), dur};
}

QVector<LyricWord> parseAngleWords(const QString& body, int lineStartMs, int lineDurationMs, QString& outPlain) {
  static const QRegularExpression kAngleRe(
      QStringLiteral(R"(<(\d{1,3}:[0-5]\d(?:[.:]\d{1,3})?|\d+,\d+(?:,\d+)?)>)"));
  QVector<QRegularExpressionMatch> matches;
  auto it = kAngleRe.globalMatch(body);
  while (it.hasNext()) {
    matches.append(it.next());
  }
  if (matches.isEmpty()) {
    return {};
  }

  struct WordTime {
    int startMs = 0;
    int durationMs = -1;
  };
  QVector<WordTime> timings;
  timings.reserve(matches.size());

  for (const auto& m : matches) {
    const QString token = m.captured(1);
    if (const auto clock = parseClockMs(token); clock.has_value()) {
      timings.append(WordTime{*clock, -1});
      continue;
    }
    const QStringList parts = token.split(QLatin1Char(','));
    if (parts.size() < 2) {
      return {};
    }
    bool okA = false;
    bool okB = false;
    const int offset = parts[0].toInt(&okA);
    const int dur = parts[1].toInt(&okB);
    if (!okA || !okB || offset < 0 || dur < 0) {
      return {};
    }
    timings.append(WordTime{lineStartMs + offset, dur});
  }

  QVector<LyricWord> words;
  QString plain;
  const QString prefix = body.left(matches.first().capturedStart());
  if (!prefix.trimmed().isEmpty()) {
    const int dur = std::max(0, timings.first().startMs - lineStartMs);
    words.append(LyricWord{lineStartMs, dur, prefix});
    plain.append(prefix);
  }

  for (qsizetype i = 0; i < matches.size(); ++i) {
    const qsizetype textStart = matches[i].capturedEnd();
    const qsizetype textEnd = (i + 1 < matches.size()) ? matches[i + 1].capturedStart() : body.size();
    const QString text = body.mid(textStart, textEnd - textStart);
    if (text.isEmpty()) {
      continue;
    }
    int dur = timings[i].durationMs;
    if (dur < 0) {
      const int nextStart = (i + 1 < timings.size())
          ? timings[i + 1].startMs
          : (lineDurationMs > 0 ? lineStartMs + lineDurationMs : timings[i].startMs);
      dur = std::max(0, nextStart - timings[i].startMs);
    }
    words.append(LyricWord{timings[i].startMs, dur, text});
    plain.append(text);
  }

  outPlain = plain.trimmed();
  return words;
}

QVector<LyricWord> parseYrcParenWords(const QString& body, int lineStartMs, QString& outPlain) {
  static const QRegularExpression kYrcWordRe(QStringLiteral(R"(\((\d+),(\d+)(?:,\d+)?\))"));
  QVector<QRegularExpressionMatch> matches;
  auto it = kYrcWordRe.globalMatch(body);
  while (it.hasNext()) {
    matches.append(it.next());
  }
  if (matches.isEmpty()) {
    return {};
  }

  const bool isAbsolute = matches.first().captured(1).toInt() >= lineStartMs && lineStartMs > 0;
  QVector<LyricWord> words;
  QString plain;

  for (qsizetype i = 0; i < matches.size(); ++i) {
    const int rawStart = matches[i].captured(1).toInt();
    const int dur = matches[i].captured(2).toInt();
    const qsizetype textStart = matches[i].capturedEnd();
    const qsizetype textEnd = (i + 1 < matches.size()) ? matches[i + 1].capturedStart() : body.size();
    const QString text = body.mid(textStart, textEnd - textStart);
    if (text.isEmpty()) {
      continue;
    }
    const int absStart = isAbsolute ? rawStart : (lineStartMs + rawStart);
    words.append(LyricWord{absStart, std::max(0, dur), text});
    plain.append(text);
  }

  if (words.isEmpty()) {
    return {};
  }
  outPlain = plain.trimmed();
  return words;
}

ParsedTrack parseSingleTrack(const QString& raw) {
  ParsedTrack track;
  if (raw.trimmed().isEmpty()) {
    return track;
  }

  static const QRegularExpression kOffsetRe(
      QStringLiteral(R"(^\s*\[offset\s*:\s*([+-]?\d+)\s*\]\s*$)"),
      QRegularExpression::CaseInsensitiveOption);
  static const QRegularExpression kLineTagRe(
      QStringLiteral(R"(\[(\d{1,3}:[0-5]\d(?:[.:]\d{1,3})?|\d+,\d+)\])"));
  static const QRegularExpression kMetaTagRe(QStringLiteral(R"(^\[[a-zA-Z]+:[^\]]*\]$)"));

  const QStringList rawLines = raw.split(QRegularExpression(QStringLiteral(R"(\r?\n)")));
  for (const QString& line : rawLines) {
    const QRegularExpressionMatch off = kOffsetRe.match(line);
    if (off.hasMatch()) {
      track.offsetMs = off.captured(1).toInt();
      break;
    }
  }

  for (const QString& rawLine : rawLines) {
    const QString trimmed = rawLine.trimmed();
    if (trimmed.isEmpty() || kMetaTagRe.match(trimmed).hasMatch()) {
      continue;
    }

    QVector<LineTiming> timings;
    qsizetype bodyStart = 0;
    auto it = kLineTagRe.globalMatch(trimmed);
    while (it.hasNext()) {
      const QRegularExpressionMatch m = it.next();
      if (m.capturedStart() != bodyStart) {
        break;
      }
      if (const auto parsed = parseLineTiming(m.captured(1), track.offsetMs); parsed.has_value()) {
        timings.append(*parsed);
        bodyStart = m.capturedEnd();
      } else {
        break;
      }
    }
    if (timings.isEmpty()) {
      continue;
    }

    const QString body = trimmed.mid(bodyStart);
    for (const LineTiming& timing : timings) {
      RawTimedLine entry;
      entry.timeMs = timing.startMs;
      entry.durationMs = timing.durationMs;
      entry.rawBody = body;

      QString extractedPlain;
      entry.words = parseAngleWords(body, timing.startMs, timing.durationMs, extractedPlain);
      if (entry.words.isEmpty()) {
        entry.words = parseYrcParenWords(body, timing.startMs, extractedPlain);
      }
      entry.plainText = entry.words.isEmpty() ? body.trimmed() : extractedPlain;
      if (entry.plainText.isEmpty()) {
        continue;
      }
      track.lines.append(std::move(entry));
    }
  }

  std::stable_sort(track.lines.begin(), track.lines.end(),
                   [](const RawTimedLine& a, const RawTimedLine& b) {
                     return a.timeMs < b.timeMs;
                   });
  return track;
}

QVector<RawTimedLine> mergePrimaryTracks(const QVector<RawTimedLine>& timed,
                                         const QVector<RawTimedLine>& plain) {
  if (timed.isEmpty()) {
    return plain;
  }
  if (plain.isEmpty()) {
    return timed;
  }
  QVector<RawTimedLine> merged = timed;
  for (const RawTimedLine& p : plain) {
    const bool duplicate = std::any_of(
        timed.begin(), timed.end(), [&](const RawTimedLine& t) {
          return std::abs(t.timeMs - p.timeMs) <= kDedupeToleranceMs;
        });
    if (!duplicate) {
      merged.append(p);
    }
  }
  std::stable_sort(merged.begin(), merged.end(),
                   [](const RawTimedLine& a, const RawTimedLine& b) {
                     return a.timeMs < b.timeMs;
                   });
  return merged;
}

QString findNearestText(const QVector<RawTimedLine>& sorted, int targetMs) {
  if (sorted.isEmpty()) {
    return {};
  }
  auto it = std::lower_bound(sorted.begin(), sorted.end(), targetMs,
                             [](const RawTimedLine& item, int ms) {
                               return item.timeMs < ms;
                             });

  QString best;
  int bestDiff = kAlignToleranceMs + 1;
  const qsizetype idx = static_cast<qsizetype>(it - sorted.begin());
  const qsizetype from = std::max<qsizetype>(0, idx - 1);
  const qsizetype to = std::min<qsizetype>(sorted.size() - 1, idx + 1);
  for (qsizetype i = from; i <= to; ++i) {
    const int diff = std::abs(sorted[i].timeMs - targetMs);
    if (diff < bestDiff) {
      bestDiff = diff;
      best = sorted[i].plainText;
    }
  }
  return best;
}

bool detectCreditLine(qsizetype index, const QString& text) {
  const QString trimmed = text.trimmed();
  if (trimmed.isEmpty()) {
    return false;
  }
  const qsizetype maxLen = (index <= 12) ? 48 : 26;
  if (trimmed.size() > maxLen) {
    return false;
  }
  static const QRegularExpression kCreditRe(
      QStringLiteral(
          R"(^(作词|作曲|词曲|编曲|配唱制作人|制作人|制作|词|曲|演唱|原唱|歌手|混音师|混音|母带|录音室|录音|吉他|贝斯|鼓|键盘|钢琴|弦乐编写|弦乐|和声编写|和声|和音|配唱|统筹|监制|企划|出品|发行|版权|OP/SP|OP|SP|Lyrics|Composer|Arranger|Producer|Mixed|Mastered)\s*[:：])"),
      QRegularExpression::CaseInsensitiveOption);
  return kCreditRe.match(trimmed).hasMatch();
}

} // namespace

QVector<LyricLine> LyricParser::parse(const QString& mainLrc,
                                      const QString& translatedLrc,
                                      const QString& romajiLrc,
                                      const QString& wordTimedLrc) {
  const ParsedTrack timedTrack = parseSingleTrack(wordTimedLrc);
  const ParsedTrack mainTrack = parseSingleTrack(mainLrc);
  const QVector<RawTimedLine> primary = mergePrimaryTracks(timedTrack.lines, mainTrack.lines);
  if (primary.isEmpty()) {
    return {};
  }

  const QVector<RawTimedLine> translations = parseSingleTrack(translatedLrc).lines;
  const QVector<RawTimedLine> romajis = parseSingleTrack(romajiLrc).lines;

  QVector<LyricLine> result;
  result.reserve(primary.size());

  for (qsizetype i = 0; i < primary.size(); ++i) {
    const RawTimedLine& src = primary[i];
    LyricLine out;
    out.timeMs = src.timeMs;
    if (src.durationMs > 0) {
      out.durationMs = src.durationMs;
    } else if (i + 1 < primary.size()) {
      out.durationMs = std::max(0, primary[i + 1].timeMs - src.timeMs);
    } else {
      out.durationMs = kDefaultLastLineDurationMs;
    }
    out.text = src.plainText;

    const QString tr = findNearestText(translations, src.timeMs);
    if (!tr.isEmpty() && tr != out.text) {
      out.translation = tr;
    }
    const QString rm = findNearestText(romajis, src.timeMs);
    if (!rm.isEmpty() && rm != out.text) {
      out.romaji = rm;
    }

    out.isCredit = detectCreditLine(i, out.text);
    out.words = src.words;
    result.append(std::move(out));
  }

  return result;
}

QVariantList LyricParser::toVariantList(const QVector<LyricLine>& lines) {
  QVariantList out;
  out.reserve(lines.size());
  for (const LyricLine& line : lines) {
    out.append(line.toVariantMap());
  }
  return out;
}

int LyricParser::activeLineIndex(const QVector<LyricLine>& lines, int positionMs) {
  if (lines.isEmpty()) {
    return -1;
  }
  int lo = 0;
  int hi = static_cast<int>(lines.size()) - 1;
  int ans = -1;
  while (lo <= hi) {
    const int mid = lo + (hi - lo) / 2;
    if (lines[mid].timeMs <= positionMs) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}

} // namespace irisonic
