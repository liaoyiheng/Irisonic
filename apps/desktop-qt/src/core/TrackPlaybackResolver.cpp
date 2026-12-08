#include "TrackPlaybackResolver.h"

#include "MusicSdkService.h"
#include "UserApiService.h"

#include <QPointer>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>
#include <memory>
#include <utility>

namespace irisonic {
namespace {

constexpr int kSearchLimit = 20;
constexpr int kMaxAlternateSources = 3;
constexpr int kMaxDurationDifferenceMs = 15000;

const QString kMusicUrlAction = QStringLiteral("musicUrl");
const QString kNoUrl = QStringLiteral("无法获取播放链接");

QString cleanTitle(QString title) {
  static const QRegularExpression brackets(QStringLiteral(R"(\([^()]*\)|（[^（）]*）|\[[^\[\]]*\]|【[^【】]*】)"));
  static const QRegularExpression featuring(QStringLiteral(R"(\s+\b(?:feat\.?|ft\.?|featuring)\s+.*$)"),
                                             QRegularExpression::CaseInsensitiveOption);
  title.remove(brackets);
  return title.remove(featuring).simplified();
}

QStringList singers(const QString& singer) {
  static const QRegularExpression separators(QStringLiteral(R"(\s+\b(?:feat\.?|ft\.?|featuring)\s+|\s+[&/×x]\s+|[,，、;；&＆/])"),
                                              QRegularExpression::CaseInsensitiveOption);
  return singer.simplified().split(separators, Qt::SkipEmptyParts);
}

QString matchKey(QString text) {
  static const QRegularExpression punctuation(QStringLiteral(R"([^\p{L}\p{N}\p{M}]+)"));
  return text.normalized(QString::NormalizationForm_KC).toCaseFolded().remove(punctuation);
}

struct MatchKey {
  QString title;
  QString fullTitle;
  QSet<QString> artists;
  int durationMs;
};

MatchKey trackKey(const MusicTrack& track) {
  MatchKey key{matchKey(cleanTitle(track.name)), matchKey(track.name), {}, track.durationMs};
  for (const QString& singer : singers(track.singer)) {
    const QString artist = matchKey(singer);
    if (!artist.isEmpty()) key.artists.insert(artist);
  }
  return key;
}

int matchScore(const MatchKey& original, const MatchKey& candidate) {
  const bool exactTitle = original.fullTitle == candidate.fullTitle;
  if (original.fullTitle.isEmpty() || (!exactTitle && (original.title.isEmpty() || original.title != candidate.title))) return 0;
  const bool knownArtists = !original.artists.isEmpty() && !candidate.artists.isEmpty();
  const bool sharedArtist = original.artists.intersects(candidate.artists);
  if (knownArtists && !sharedArtist) return 0;
  const bool knownDuration = original.durationMs > 0 && candidate.durationMs > 0;
  const int durationDifference = knownDuration ? qAbs(original.durationMs - candidate.durationMs) : 0;
  if (durationDifference > kMaxDurationDifferenceMs || (!sharedArtist && (!exactTitle || !knownDuration))) return 0;
  return (exactTitle ? 100 : 80) + (sharedArtist ? 40 : 0)
         + (knownDuration ? 15 - durationDifference / 1000 : 0);
}

// Keep banner context when the raw SDK error follows a Chinese label.
const QRegularExpression& bannerPrefix() {
  static const QRegularExpression prefix(
      QStringLiteral(R"(^(?=[^:：\r\n]*\p{Han})([^:：\r\n]+?)(?:\s*\(HTTP\s+[45](?:\d{2}|xx)\))?([:：]\s*).+$)"),
      QRegularExpression::DotMatchesEverythingOption | QRegularExpression::CaseInsensitiveOption);
  return prefix;
}

enum class ErrorKind { Other, RateLimit, Match, Copyright, Source, Timeout, Http };

ErrorKind errorKind(const QString& error) {
  static const QRegularExpression http(QStringLiteral(R"(\bHTTP\s*(?:error\s*[:=]?\s*)?[45](?:\d{2}|xx)\b)"),
                                        QRegularExpression::CaseInsensitiveOption);
  const QString lower = error.toLower();
  const auto has = [&lower](const char* text) { return lower.contains(QLatin1String(text)); };
  if (has("try max num")) return ErrorKind::RateLimit;
  if (has("strict cross-source") || has("no match") || has("track not found")) return ErrorKind::Match;
  if (has("copyright") || has("paywall") || has("vip only")
      || error.contains(QStringLiteral("版权")) || error.contains(QStringLiteral("付费"))) return ErrorKind::Copyright;
  if (has("unsupported source") || has("source not supported") || has("platform not supported")
      || error.contains(QStringLiteral("不支持平台")) || error.contains(QStringLiteral("不支持该平台"))) return ErrorKind::Source;
  if (has("timeout") || has("timed out") || error.contains(QStringLiteral("超时"))) return ErrorKind::Timeout;
  if (http.match(error).hasMatch()) return ErrorKind::Http;
  return ErrorKind::Other;
}

QString friendlyMessage(ErrorKind kind) {
  switch (kind) {
    case ErrorKind::RateLimit: return QStringLiteral("平台接口暂时繁忙，请稍后重试或切换其他平台");
    case ErrorKind::Match: return QStringLiteral("未找到匹配的歌曲");
    case ErrorKind::Copyright: return QStringLiteral("该歌曲受版权或付费限制，暂时无法播放");
    case ErrorKind::Source: return QStringLiteral("当前自定义音源不支持此平台");
    case ErrorKind::Timeout: return QStringLiteral("请求超时，请稍后重试");
    case ErrorKind::Http: return QStringLiteral("平台请求失败，请稍后重试");
    case ErrorKind::Other: return {};
  }
  return {};
}

} // namespace

TrackPlaybackResolver::TrackPlaybackResolver(MusicSdkService* sdk, UserApiService* userApi, QObject* parent)
    : QObject(parent), m_sdk(sdk), m_userApi(userApi) {}

void TrackPlaybackResolver::cancelPending() { ++m_generation; }

QString TrackPlaybackResolver::sourceDisplayName(const QString& source) {
  if (source == QLatin1String("tx")) return QStringLiteral("QQ 音乐");
  if (source == QLatin1String("wy")) return QStringLiteral("网易云");
  if (source == QLatin1String("kg")) return QStringLiteral("酷狗");
  if (source == QLatin1String("kw")) return QStringLiteral("酷我");
  if (source == QLatin1String("mg")) return QStringLiteral("咪咕");
  return source;
}

QString TrackPlaybackResolver::formatFriendlyError(const QString& rawError, bool afterFallback) {
  const auto prefix = bannerPrefix().match(rawError);
  const QString message = friendlyMessage(errorKind(rawError));
  if (afterFallback) {
    return message.isEmpty() ? QStringLiteral("自动换源后仍无法播放，请尝试其他音源脚本")
                             : QStringLiteral("自动换源后仍无法播放：") + message;
  }
  if (message.isEmpty()) return rawError;
  return prefix.hasMatch() ? prefix.captured(1) + prefix.captured(2) + message : message;
}

bool TrackPlaybackResolver::isTerminalSourceError(const QString& error) {
  const ErrorKind kind = errorKind(error);
  if (kind == ErrorKind::Match || kind == ErrorKind::Copyright || kind == ErrorKind::Source) return true;
  return error.contains(QStringLiteral("自定义音源已")) || error.contains(QStringLiteral("未启用自定义音源"))
         || error.contains(QStringLiteral("自定义音源未就绪"));
}

QStringList TrackPlaybackResolver::candidateQualities(const MusicTrack& track, const QString& preferred) const {
  const QStringList supported = m_userApi->supportedQualities(track.source);
  QStringList candidates{preferred, QStringLiteral("320k"), QStringLiteral("128k"), QStringLiteral("flac")};
  candidates.removeAll(QString());
  candidates.removeDuplicates();
  if (supported.isEmpty()) return candidates;
  candidates.removeIf([&supported](const QString& quality) { return !supported.contains(quality); });
  if (candidates.isEmpty()) return {supported.contains(QStringLiteral("flac24bit")) ? QStringLiteral("flac24bit") : supported.first()};
  return candidates;
}

void TrackPlaybackResolver::resolve(const MusicTrack& track, const QString& preferredQuality,
                                    StatusCallback onStatus, DoneCallback onDone) {
  const quint64 gen = ++m_generation;
  if (!onDone) return;
  tryQualitiesOnTrack(gen, track, candidateQualities(track, preferredQuality), 0, false,
      [this, gen, track, preferredQuality, onStatus = std::move(onStatus), onDone = std::move(onDone)]
      (const PlaybackResolveResult& result) {
        if (!result.url.isEmpty()) { onDone(result); return; }
        beginCrossSourceFallback(gen, track, preferredQuality, result.error, onStatus, onDone);
      });
}

void TrackPlaybackResolver::tryQualitiesOnTrack(quint64 gen, const MusicTrack& track, const QStringList& qualities,
                                                qsizetype index, bool isFallback, DoneCallback onDone) {
  const QString quality = qualities.at(index);
  const QPointer<TrackPlaybackResolver> self(this);
  m_userApi->getMusicUrl(track, quality,
      [self, gen, track, qualities, index, quality, isFallback, onDone = std::move(onDone)]
      (const QString& url, const QString& error) {
        if (!self || self->m_generation != gen) return;
        if (error.isEmpty() && !url.isEmpty()) { onDone({url, track.source, quality, isFallback, {}}); return; }
        if (isTerminalSourceError(error) || index + 1 == qualities.size()) {
          onDone({{}, {}, {}, false, error.isEmpty() ? kNoUrl : error});
          return;
        }
        self->tryQualitiesOnTrack(gen, track, qualities, index + 1, isFallback, onDone);
      });
}

QVector<MusicTrack> TrackPlaybackResolver::rankAlternates(const MusicTrack& original,
                                                         const QVector<MusicTrack>& results,
                                                         const UserApiService* userApi) {
  struct Match { int score; MusicTrack track; };
  QVector<Match> matches;
  const MatchKey originalKey = trackKey(original);
  const QStringList sources = MusicSdkService::onlineSources();
  for (const MusicTrack& track : results) {
    if (track.id.isEmpty() || track.source == original.source || !sources.contains(track.source)
        || !userApi->supportsAction(track.source, kMusicUrlAction)) continue;
    const int score = matchScore(originalKey, trackKey(track));
    if (score > 0) matches.append(Match{score, track});
  }
  std::stable_sort(matches.begin(), matches.end(), [](const Match& a, const Match& b) { return a.score > b.score; });
  QVector<MusicTrack> ranked;
  QSet<QString> seen;
  for (const Match& match : matches) {
    if (seen.contains(match.track.source)) continue;
    seen.insert(match.track.source);
    ranked.append(match.track);
    if (ranked.size() == kMaxAlternateSources) break;
  }
  return ranked;
}

void TrackPlaybackResolver::beginCrossSourceFallback(quint64 gen, const MusicTrack& original,
                                                     const QString& preferredQuality, const QString& primaryError,
                                                     StatusCallback onStatus, DoneCallback onDone) {
  QStringList sources = MusicSdkService::onlineSources();
  sources.removeIf([&](const QString& source) {
    return source == original.source || !m_userApi->supportsAction(source, kMusicUrlAction);
  });
  QString title = cleanTitle(original.name);
  if (title.isEmpty()) title = original.name.simplified();
  if (!m_sdk->isReady() || title.isEmpty() || sources.isEmpty()) {
    const QString friendly = friendlyMessage(errorKind(primaryError));
    onDone({{}, {}, {}, false, friendly.isEmpty() ? kNoUrl : friendly});
    return;
  }
  const QString query = (title + QLatin1Char(' ') + singers(original.singer).value(0)).trimmed();
  if (onStatus) onStatus(QStringLiteral("当前音源不可用，正在自动换源…"));
  if (m_generation != gen) return;
  struct Search { qsizetype remaining; QVector<QVector<MusicTrack>> results; };
  const auto search = std::make_shared<Search>(Search{sources.size(), QVector<QVector<MusicTrack>>(sources.size())});
  const QPointer<TrackPlaybackResolver> self(this);
  for (qsizetype i = 0; i < sources.size(); ++i) {
    m_sdk->searchMusic(sources.at(i), query, 1, kSearchLimit,
        [self, gen, search, i, original, preferredQuality, primaryError, onStatus, onDone]
        (const QVector<MusicTrack>& tracks, const QString& error) {
          if (!self || self->m_generation != gen) return;
          if (error.isEmpty()) search->results[i] = tracks;
          if (--search->remaining != 0) return;
          QVector<MusicTrack> results;
          for (const auto& bucket : std::as_const(search->results)) results.append(bucket);
          self->tryAlternateCandidates(gen, rankAlternates(original, results, self->m_userApi), 0,
                                       preferredQuality, primaryError, onStatus, onDone);
        });
  }
}

void TrackPlaybackResolver::tryAlternateCandidates(quint64 gen, const QVector<MusicTrack>& candidates, int index,
                                                   const QString& preferredQuality, const QString& primaryError,
                                                   StatusCallback onStatus, DoneCallback onDone) {
  if (index >= candidates.size()) { onDone({{}, {}, {}, false, formatFriendlyError(primaryError, true)}); return; }
  const MusicTrack& track = candidates.at(index);
  if (onStatus) onStatus(QStringLiteral("正在尝试自动换源：%1…").arg(sourceDisplayName(track.source)));
  if (m_generation != gen) return;
  tryQualitiesOnTrack(gen, track, candidateQualities(track, preferredQuality), 0, true,
      [this, gen, candidates, index, preferredQuality, primaryError, onStatus = std::move(onStatus), onDone = std::move(onDone)]
      (const PlaybackResolveResult& result) {
        if (!result.url.isEmpty()) { onDone(result); return; }
        tryAlternateCandidates(gen, candidates, index + 1, preferredQuality, primaryError, onStatus, onDone);
      });
}

} // namespace irisonic
