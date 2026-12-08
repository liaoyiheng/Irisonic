#include "core/MpvAudioEngine.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QMetaObject>
#include <QUrl>

#include <algorithm>
#include <clocale>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#include <type_traits>
#include <vector>

namespace irisonic {
namespace {

constexpr const char* kDefaultAudioUserAgent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

// Minimal ABI-compatible libmpv C definitions (matches libmpv client.h).
struct mpv_handle;
struct mpv_node_list;
struct mpv_byte_array;
enum mpv_format {
  MPV_FORMAT_NONE = 0,
  MPV_FORMAT_STRING = 1,
  MPV_FORMAT_FLAG = 3,
  MPV_FORMAT_INT64 = 4,
  MPV_FORMAT_DOUBLE = 5,
  MPV_FORMAT_NODE = 6,
  MPV_FORMAT_NODE_ARRAY = 7,
  MPV_FORMAT_NODE_MAP = 8,
};
struct mpv_node {
  union {
    char* string;
    int flag;
    int64_t int64;
    double double_;
    mpv_node_list* list;
    mpv_byte_array* ba;
  } u;
  mpv_format format;
};
struct mpv_node_list {
  int num;
  mpv_node* values;
  char** keys;
};
enum mpv_event_id {
  MPV_EVENT_NONE = 0,
  MPV_EVENT_SHUTDOWN = 1,
  MPV_EVENT_COMMAND_REPLY = 5,
  MPV_EVENT_START_FILE = 6,
  MPV_EVENT_END_FILE = 7,
  MPV_EVENT_FILE_LOADED = 8,
  MPV_EVENT_AUDIO_RECONFIG = 18,
  MPV_EVENT_PLAYBACK_RESTART = 21,
  MPV_EVENT_PROPERTY_CHANGE = 22,
};
enum mpv_end_file_reason {
  MPV_END_FILE_REASON_EOF = 0,
  MPV_END_FILE_REASON_ERROR = 4,
};
struct mpv_event_property {
  const char* name;
  mpv_format format;
  void* data;
};
struct mpv_event_command {
  mpv_node result;
};
struct mpv_event_start_file {
  int64_t playlist_entry_id;
};
struct mpv_event_end_file {
  mpv_end_file_reason reason;
  int error;
  int64_t playlist_entry_id;
  int64_t playlist_insert_id;
  int playlist_insert_num_entries;
};
struct mpv_event {
  mpv_event_id event_id;
  int error;
  uint64_t reply_userdata;
  void* data;
};

constexpr uint64_t kObsTimePos = 1, kObsDuration = 2;
constexpr uint64_t kObsPause = 3, kObsBuffering = 4, kObsIdleActive = 5, kObsMetadata = 6;

const mpv_node* mapValue(const mpv_node& node, const char* key) {
  if (node.format != MPV_FORMAT_NODE_MAP) return nullptr;
  const auto& list = *node.u.list;
  for (int i = 0; i < list.num; ++i) {
    if (std::strcmp(list.keys[i], key) == 0) return &list.values[i];
  }
  return nullptr;
}

int64_t mapInt(const mpv_node& node, const char* key) {
  const auto* value = mapValue(node, key);
  return value && value->format == MPV_FORMAT_INT64 ? value->u.int64 : 0;
}

QString localAudioPath(const QString& input) {
  QString path = input;
  if (input.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
    QUrl url(input, QUrl::StrictMode);
    if (!url.isValid() || url.hasQuery() || url.hasFragment() || !url.userInfo().isEmpty() ||
        url.port() != -1 || (!url.host().isEmpty() && url.host() != QLatin1String("localhost"))) {
      return {};
    }
    url.setHost({});
    path = url.toLocalFile();
  }
  path = QDir::fromNativeSeparators(path);
  if (path.contains(QChar::Null) || path.startsWith(QLatin1String("//"))) return {};
  const int colon = path.indexOf(QLatin1Char(':'));
  if (colon != -1) {
    const QChar drive = path.front().toLower();
    if (colon != 1 || drive < QLatin1Char('a') || drive > QLatin1Char('z') ||
        path.size() < 3 || path.at(2) != QLatin1Char('/') || path.lastIndexOf(QLatin1Char(':')) != colon) {
      return {};
    }
    return path;
  }
#ifdef Q_OS_WIN
  // Without a drive letter a rooted Windows path is relative to the current drive.
  return {};
#else
  return path.startsWith(QLatin1Char('/')) ? path : QString{};
#endif
}

int64_t playingEntryId(const mpv_node& playlist) {
  if (playlist.format != MPV_FORMAT_NODE_ARRAY) return 0;
  const auto& list = *playlist.u.list;
  for (int i = 0; i < list.num; ++i) {
    const auto& entry = list.values[i];
    const auto* playing = mapValue(entry, "playing");
    if (playing && playing->format == MPV_FORMAT_FLAG && playing->u.flag) return mapInt(entry, "id");
  }
  return 0;
}

} // namespace

struct MpvAudioEngine::MpvApi {
  mpv_handle* (*create)() = nullptr;
  int (*initialize)(mpv_handle*) = nullptr;
  void (*terminateDestroy)(mpv_handle*) = nullptr;
  int (*setOptionString)(mpv_handle*, const char*, const char*) = nullptr;
  int (*getProperty)(mpv_handle*, const char*, mpv_format, void*) = nullptr;
  void (*freeNodeContents)(mpv_node*) = nullptr;
  int (*setProperty)(mpv_handle*, const char*, mpv_format, void*) = nullptr;
  int (*setPropertyString)(mpv_handle*, const char*, const char*) = nullptr;
  int (*command)(mpv_handle*, const char**) = nullptr;
  int (*commandAsync)(mpv_handle*, uint64_t, const char**) = nullptr;
  int (*observeProperty)(mpv_handle*, uint64_t, const char*, mpv_format) = nullptr;
  mpv_event* (*waitEvent)(mpv_handle*, double) = nullptr;
  void (*setWakeupCallback)(mpv_handle*, void (*)(void*), void*) = nullptr;
  const char* (*errorString)(int) = nullptr;

  bool resolve(QLibrary& lib, QString* errorOut) {
    auto loadSym = [&](const char* name, auto& target) -> bool {
      target = reinterpret_cast<std::remove_reference_t<decltype(target)>>(lib.resolve(name));
      if (target == nullptr && errorOut != nullptr) {
        *errorOut = QStringLiteral("Missing libmpv symbol: %1").arg(QLatin1String(name));
      }
      return target != nullptr;
    };
    return loadSym("mpv_create", create) && loadSym("mpv_initialize", initialize) &&
           loadSym("mpv_terminate_destroy", terminateDestroy) &&
           loadSym("mpv_set_option_string", setOptionString) &&
           loadSym("mpv_get_property", getProperty) &&
           loadSym("mpv_free_node_contents", freeNodeContents) &&
           loadSym("mpv_set_property", setProperty) &&
           loadSym("mpv_set_property_string", setPropertyString) &&
           loadSym("mpv_command", command) &&
           loadSym("mpv_command_async", commandAsync) &&
           loadSym("mpv_observe_property", observeProperty) &&
           loadSym("mpv_wait_event", waitEvent) &&
           loadSym("mpv_set_wakeup_callback", setWakeupCallback) &&
           loadSym("mpv_error_string", errorString);
  }
};

MpvAudioEngine::MpvAudioEngine(QObject* parent)
    : QObject(parent), api_(std::make_unique<MpvApi>()) {}

MpvAudioEngine::~MpvAudioEngine() { shutdownMpv(); }

void MpvAudioEngine::shutdownMpv() {
  if (mpvHandle_ != nullptr && api_ != nullptr) {
    auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
    api_->setWakeupCallback(ctx, nullptr, nullptr);
    api_->terminateDestroy(ctx);
    mpvHandle_ = nullptr;
  }
  initialized_ = false;
  loadRequested_ = false;
  hasActiveFile_ = false;
  inputSampleRate_ = 0;
  inputChannelCount_ = 0;
  requestedEntryId_ = 0;
  requestedLocalAudioPath_.clear();
  startedEntryId_ = 0;
  fileLoaded_ = false;
  endReason_.reset();
  appliedAudioFilters_.clear();
  rejectedAudioFilters_.clear();
  audioFiltersPending_ = false;
  replayGain_ = {};
  if (library_.isLoaded()) library_.unload();
  setLoadedLocalAudioPath({});
}

bool MpvAudioEngine::initialize(QString* errorOut) {
  if (initialized_) return true;

  const QString appDirDll =
      QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("libmpv-2.dll"));
  library_.setFileName(QFileInfo::exists(appDirDll) ? appDirDll : QStringLiteral("libmpv-2"));
  if (!library_.load()) {
    if (errorOut != nullptr) {
      *errorOut = QStringLiteral("Failed to load libmpv-2.dll (%1): %2")
                      .arg(library_.fileName(), library_.errorString());
    }
    return false;
  }
  if (!api_->resolve(library_, errorOut)) {
    library_.unload();
    return false;
  }

  std::setlocale(LC_NUMERIC, "C");
  mpv_handle* ctx = api_->create();
  if (ctx == nullptr) {
    if (errorOut != nullptr) *errorOut = QStringLiteral("mpv_create() returned null");
    library_.unload();
    return false;
  }

  api_->setOptionString(ctx, "vo", "null");
  api_->setOptionString(ctx, "vid", "no");
  api_->setOptionString(ctx, "audio-display", "no");
  api_->setOptionString(ctx, "keep-open", "no");
  api_->setOptionString(ctx, "ytdl", "no");
  api_->setOptionString(ctx, "demuxer-max-bytes", "32MiB");
  api_->setOptionString(ctx, "network-timeout", "20");
  api_->setOptionString(ctx, "user-agent", kDefaultAudioUserAgent);
  api_->setOptionString(ctx, "volume", QByteArray::number(volume_).constData());

  const int initErr = api_->initialize(ctx);
  if (initErr < 0) {
    if (errorOut != nullptr) {
      *errorOut = QStringLiteral("mpv_initialize() failed: %1")
                      .arg(QString::fromUtf8(api_->errorString(initErr)));
    }
    api_->terminateDestroy(ctx);
    library_.unload();
    return false;
  }

  mpvHandle_ = ctx;
  api_->observeProperty(ctx, kObsTimePos, "time-pos", MPV_FORMAT_DOUBLE);
  api_->observeProperty(ctx, kObsDuration, "duration", MPV_FORMAT_DOUBLE);
  api_->observeProperty(ctx, kObsPause, "pause", MPV_FORMAT_FLAG);
  api_->observeProperty(ctx, kObsBuffering, "paused-for-cache", MPV_FORMAT_FLAG);
  api_->observeProperty(ctx, kObsIdleActive, "idle-active", MPV_FORMAT_FLAG);
  api_->observeProperty(ctx, kObsMetadata, "metadata", MPV_FORMAT_NONE);
  api_->setWakeupCallback(ctx, &MpvAudioEngine::onMpvWakeup, this);

  initialized_ = true;
  setPlaybackSpeed(m_playbackSpeed);
  return true;
}

bool MpvAudioEngine::isAvailable() const { return initialized_ && mpvHandle_ != nullptr; }

void MpvAudioEngine::applyHeaders(const QVariantMap& headers) {
  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  QByteArray userAgent(kDefaultAudioUserAgent);
  QByteArray referer;
  std::vector<QByteArray> extraFields;

  for (auto it = headers.constBegin(); it != headers.constEnd(); ++it) {
    const QString key = it.key().trimmed();
    const QString val = it.value().toString().trimmed();
    if (key.isEmpty() || val.isEmpty()) continue;
    const QString lower = key.toLower();
    if (lower == QLatin1String("user-agent")) {
      userAgent = val.toUtf8();
    } else if (lower == QLatin1String("referer") || lower == QLatin1String("referrer")) {
      referer = val.toUtf8();
    } else {
      extraFields.push_back((key + QStringLiteral(": ") + val).toUtf8());
    }
  }

  api_->setPropertyString(ctx, "user-agent", userAgent.constData());
  api_->setPropertyString(ctx, "referrer", referer.constData());
  if (extraFields.empty()) {
    api_->setPropertyString(ctx, "http-header-fields", "");
    return;
  }

  std::vector<mpv_node> nodes(extraFields.size());
  for (size_t i = 0; i < extraFields.size(); ++i) {
    nodes[i].format = MPV_FORMAT_STRING;
    nodes[i].u.string = extraFields[i].data();
  }
  mpv_node_list list{static_cast<int>(nodes.size()), nodes.data(), nullptr};
  mpv_node arrayNode{};
  arrayNode.format = MPV_FORMAT_NODE_ARRAY;
  arrayNode.u.list = &list;
  api_->setProperty(ctx, "http-header-fields", MPV_FORMAT_NODE, &arrayNode);
}

bool MpvAudioEngine::openUrl(const QString& url, qint64 startPosMs) {
  return openUrl(url, QVariantMap{}, true, startPosMs);
}

bool MpvAudioEngine::hasActiveFile() const { return hasActiveFile_; }

bool MpvAudioEngine::openUrl(const QString& url, const QVariantMap& headers, bool autoPlay, qint64 startPosMs) {
  if (!isAvailable()) {
    emit playbackError(QStringLiteral("Audio engine not initialized"));
    return false;
  }
  const QString trimmed = url.trimmed();
  if (trimmed.isEmpty()) {
    emit playbackError(QStringLiteral("Empty playback URL"));
    return false;
  }

  // A chain from the preceding decoder must not initialize against this file.
  if (!applyAudioFilterChain(QString{})) {
    emit playbackError(QStringLiteral("Could not clear the audio filters before loading"));
    return false;
  }
  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  applyHeaders(headers);
  int pauseFlag = autoPlay ? 0 : 1;
  api_->setProperty(ctx, "pause", MPV_FORMAT_FLAG, &pauseFlag);

  const QByteArray urlUtf8 = trimmed.toUtf8();
  // loadfile applies this start offset only to the new playlist entry.
  const QByteArray start = "start=+" + QByteArray::number(static_cast<double>(startPosMs) / 1000.0, 'f', 3);
  const char* args[] = {"loadfile", urlUtf8.constData(), "replace", startPosMs > 0 ? "-1" : nullptr,
                        startPosMs > 0 ? start.constData() : nullptr, nullptr};
  const auto requestId = loadRequestId_ + 1;
  const int err = api_->commandAsync(ctx, requestId, args);
  if (err < 0) {
    emit playbackError(QStringLiteral("Failed to load audio URL: %1")
                           .arg(QString::fromUtf8(api_->errorString(err))));
    return false;
  }
  loadRequestId_ = requestId;
  loadRequested_ = true;
  hasActiveFile_ = false;
  audioFiltersPending_ = true;
  rejectedAudioFilters_.clear();
  requestedEntryId_ = 0;
  requestedLocalAudioPath_ = localAudioPath(trimmed);
  setLoadedLocalAudioPath({});
  setReplayGain({});
  setInputAudioFormat(0, 0);
  setBuffering(true);
  const qint64 position = std::max<qint64>(0, startPosMs);
  if (positionMs_ != position) {
    positionMs_ = position;
    emit positionChanged(position);
  }
  if (durationMs_ != 0) {
    durationMs_ = 0;
    emit durationChanged(0);
  }
  return true;
}

void MpvAudioEngine::play() {
  if (!isAvailable()) return;
  int pauseFlag = 0;
  api_->setProperty(static_cast<mpv_handle*>(mpvHandle_), "pause", MPV_FORMAT_FLAG, &pauseFlag);
}

void MpvAudioEngine::pause() {
  if (!isAvailable()) return;
  int pauseFlag = 1;
  api_->setProperty(static_cast<mpv_handle*>(mpvHandle_), "pause", MPV_FORMAT_FLAG, &pauseFlag);
}

void MpvAudioEngine::togglePlayPause() {
  if (isPlaying_) pause();
  else play();
}

void MpvAudioEngine::stop() {
  if (!isAvailable()) return;
  const char* args[] = {"stop", nullptr};
  api_->commandAsync(static_cast<mpv_handle*>(mpvHandle_), 0, args);
  loadRequested_ = false;
  hasActiveFile_ = false;
  requestedEntryId_ = 0;
  requestedLocalAudioPath_.clear();
  setLoadedLocalAudioPath({});
  setReplayGain({});
  setInputAudioFormat(0, 0);
  setBuffering(false);
  if (positionMs_ != 0) {
    positionMs_ = 0;
    emit positionChanged(0);
  }
  updatePlayingState();
}

void MpvAudioEngine::seekMs(qint64 positionMs) {
  if (!isAvailable()) return;
  const qint64 clamped = std::max<qint64>(0, positionMs);
  const QByteArray secStr = QByteArray::number(static_cast<double>(clamped) / 1000.0, 'f', 3);
  const char* args[] = {"seek", secStr.constData(), "absolute", nullptr};
  api_->commandAsync(static_cast<mpv_handle*>(mpvHandle_), 0, args);
}

void MpvAudioEngine::setVolume(int percent) {
  volume_ = std::clamp(percent, 0, 100);
  if (!isAvailable()) return;
  double vol = static_cast<double>(volume_);
  api_->setProperty(static_cast<mpv_handle*>(mpvHandle_), "volume", MPV_FORMAT_DOUBLE, &vol);
}

bool MpvAudioEngine::setAudioFilters(const QString& afChain) {
  m_audioFilters = afChain;
  if (!isAvailable() || !hasActiveFile_) {
    audioFiltersPending_ = true;
    return true;
  }
  audioFiltersPending_ = false;
  // Decoder and metadata notifications can request the same graph repeatedly.
  if (rejectedAudioFilters_.contains(afChain)) return false;
  if (applyAudioFilterChain(afChain)) return true;
  if (afChain.isEmpty()) return false;
  rejectedAudioFilters_.insert(afChain);
  // mpv restores its previous graph on rejection. Clear it once for this update.
  if (!applyAudioFilterChain(QString{})) qWarning("libmpv could not restore dry audio");
  return false;
}

bool MpvAudioEngine::applyAudioFilterChain(const QString& chain) {
  if (appliedAudioFilters_ == chain) return true;
  const auto graph = chain.toUtf8();
  const char* args[] = {"af", "set", graph.constData(), nullptr};
  // A plain af property write returns success even when lavfi initialization fails.
  const int error = api_->command(static_cast<mpv_handle*>(mpvHandle_), args);
  if (error < 0) {
    qWarning("libmpv rejected the audio filter chain: %s", api_->errorString(error));
    return false;
  }
  appliedAudioFilters_ = chain;
  return true;
}

void MpvAudioEngine::applyPendingAudioFilters() {
  if (!audioFiltersPending_) return;
  const auto chain = m_audioFilters;
  setAudioFilters(chain);
}

bool MpvAudioEngine::setPlaybackSpeed(double speed) {
  if (std::isnan(speed)) return false;
  m_playbackSpeed = std::clamp(speed, 0.5, 2.0);
  if (!isAvailable()) return true;
  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  const QByteArray value = QByteArray::number(m_playbackSpeed, 'f', 2);
  return api_->setPropertyString(ctx, "speed", value.constData()) >= 0;
}

qint64 MpvAudioEngine::positionMs() const { return positionMs_; }
qint64 MpvAudioEngine::durationMs() const { return durationMs_; }
bool MpvAudioEngine::isPlaying() const { return isPlaying_; }
int MpvAudioEngine::volume() const { return volume_; }

void MpvAudioEngine::onMpvWakeup(void* ctx) {
  auto* self = static_cast<MpvAudioEngine*>(ctx);
  if (self != nullptr && !self->wakeupPending_.exchange(true, std::memory_order_acq_rel)) {
    QMetaObject::invokeMethod(self, &MpvAudioEngine::processEvents, Qt::QueuedConnection);
  }
}

void MpvAudioEngine::processEvents() {
  wakeupPending_.store(false, std::memory_order_release);
  if (!isAvailable()) return;

  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  while (true) {
    mpv_event* ev = api_->waitEvent(ctx, 0.0);
    if (ev == nullptr || ev->event_id == MPV_EVENT_NONE) break;

    switch (ev->event_id) {
      case MPV_EVENT_COMMAND_REPLY:
        if (!loadRequested_ || ev->reply_userdata != loadRequestId_) break;
        if (ev->error >= 0) {
          const auto* command = static_cast<const mpv_event_command*>(ev->data);
          if (command) requestedEntryId_ = mapInt(command->result, "playlist_entry_id");
          updateFileLoadState();
          break;
        }
        loadRequested_ = false;
        requestedLocalAudioPath_.clear();
        setInputAudioFormat(0, 0);
        setBuffering(false);
        updatePlayingState();
        emit playbackError(QStringLiteral("Failed to load audio URL: %1")
                               .arg(QString::fromUtf8(api_->errorString(ev->error))));
        break;
      case MPV_EVENT_START_FILE: {
        const auto* start = static_cast<const mpv_event_start_file*>(ev->data);
        startedEntryId_ = start ? start->playlist_entry_id : 0;
        fileLoaded_ = false;
        endReason_.reset();
        updateFileLoadState();
        break;
      }
      case MPV_EVENT_FILE_LOADED:
        // This event has no payload; the preceding START_FILE identifies it.
        fileLoaded_ = true;
        updateFileLoadState();
        break;
      case MPV_EVENT_PLAYBACK_RESTART:
      case MPV_EVENT_AUDIO_RECONFIG:
        if (isCurrentEntry(startedEntryId_) && hasActiveFile_) refreshInputAudioFormat();
        break;
      case MPV_EVENT_PROPERTY_CHANGE: {
        if (ev->reply_userdata == kObsMetadata) {
          refreshReplayGain();
          break;
        }
        const auto* prop = static_cast<const mpv_event_property*>(ev->data);
        if (prop != nullptr) handlePropertyChange(prop->name, prop->format, prop->data);
        break;
      }
      case MPV_EVENT_END_FILE: {
        const auto* ef = static_cast<const mpv_event_end_file*>(ev->data);
        if (!ef) break;
        if (ef->playlist_entry_id == startedEntryId_) {
          fileLoaded_ = false;
          endReason_ = ef->reason;
          endError_ = ef->error;
        }
        if (isCurrentEntry(ef->playlist_entry_id)) finishCurrentEntry(ef->reason, ef->error);
        break;
      }
      case MPV_EVENT_SHUTDOWN:
        loadRequested_ = false;
        hasActiveFile_ = false;
        idleActive_ = true;
        requestedEntryId_ = 0;
        requestedLocalAudioPath_.clear();
        setLoadedLocalAudioPath({});
        setReplayGain({});
        setInputAudioFormat(0, 0);
        setBuffering(false);
        updatePlayingState();
        return;
      default:
        break;
    }
  }
}

void MpvAudioEngine::handlePropertyChange(const char* name, int format, void* data) {
  if (name == nullptr || data == nullptr) return;
  if (format == MPV_FORMAT_DOUBLE) {
    if (!loadRequested_) return;
    const double seconds = *static_cast<const double*>(data);
    if (!std::isfinite(seconds)) return;
    const qint64 ms = std::max<qint64>(0, std::llround(seconds * 1000.0));
    if (std::strcmp(name, "time-pos") == 0 && ms != positionMs_) {
      positionMs_ = ms;
      emit positionChanged(ms);
    } else if (std::strcmp(name, "duration") == 0 && ms != durationMs_) {
      durationMs_ = ms;
      emit durationChanged(ms);
    }
    return;
  }
  if (format != MPV_FORMAT_FLAG) return;
  const bool flag = *static_cast<const int*>(data) != 0;
  if (std::strcmp(name, "pause") == 0) {
    paused_ = flag;
    updatePlayingState();
  } else if (std::strcmp(name, "paused-for-cache") == 0) {
    if (hasActiveFile_) setBuffering(flag);
  } else if (std::strcmp(name, "idle-active") == 0) {
    idleActive_ = flag;
    if (idleActive_) {
      hasActiveFile_ = false;
      setInputAudioFormat(0, 0);
    }
    updatePlayingState();
  }
}

void MpvAudioEngine::refreshInputAudioFormat() {
  // Read one snapshot of the decoder output, before filters or output conversion.
  mpv_node params{};
  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  if (api_->getProperty(ctx, "audio-params", MPV_FORMAT_NODE, &params) < 0) {
    setInputAudioFormat(0, 0);
    return;
  }
  const auto positiveInt = [&params](const char* key) {
    const auto value = mapInt(params, key);
    return value > 0 && value <= std::numeric_limits<int>::max() ? static_cast<int>(value) : 0;
  };
  const auto rate = positiveInt("samplerate");
  const auto channels = positiveInt("channel-count");
  api_->freeNodeContents(&params);
  setInputAudioFormat(rate, channels);
}

void MpvAudioEngine::setInputAudioFormat(int rate, int channels) {
  // Updating af may trigger AUDIO_RECONFIG. Notify only when decoder input changes.
  const bool rateChanged = inputSampleRate_ != rate;
  const bool channelsChanged = inputChannelCount_ != channels;
  inputSampleRate_ = rate;
  inputChannelCount_ = channels;
  if (rateChanged) emit inputSampleRateChanged(rate);
  if (channelsChanged && inputChannelCount_ == channels) emit inputChannelCountChanged(channels);
}

bool MpvAudioEngine::isCurrentEntry(qint64 entryId) const {
  return loadRequested_ && entryId != 0 && entryId == requestedEntryId_;
}

void MpvAudioEngine::updateFileLoadState() {
  const auto entryId = startedEntryId_;
  if (!isCurrentEntry(entryId)) return;
  if (endReason_) {
    // A very short or failing load may have ended before its reply was handled.
    finishCurrentEntry(*endReason_, endError_);
    return;
  }
  hasActiveFile_ = fileLoaded_;
  idleActive_ = false;
  if (hasActiveFile_) {
    refreshInputAudioFormat();
    refreshReplayGain();
    if (isCurrentEntry(entryId)) applyPendingAudioFilters();
  } else {
    setInputAudioFormat(0, 0);
  }
  if (!isCurrentEntry(entryId)) return;
  setBuffering(!hasActiveFile_);
  updatePlayingState();
}

void MpvAudioEngine::finishCurrentEntry(int reason, int error) {
  requestedEntryId_ = 0;
  requestedLocalAudioPath_.clear();
  hasActiveFile_ = false;
  setLoadedLocalAudioPath({});
  setReplayGain({});
  setInputAudioFormat(0, 0);
  setBuffering(false);
  updatePlayingState();
  if (reason == MPV_END_FILE_REASON_EOF) emit trackEnded();
  if (reason == MPV_END_FILE_REASON_ERROR) {
    const char* errText = api_->errorString(error);
    emit playbackError(QStringLiteral("Playback error: %1")
                           .arg(QString::fromUtf8(errText != nullptr ? errText : "unknown")));
  }
}

void MpvAudioEngine::refreshReplayGain() {
  const auto entryId = requestedEntryId_;
  if (!entryId) return;
  auto* ctx = static_cast<mpv_handle*>(mpvHandle_);
  const auto matchesPlayingEntry = [&] {
    mpv_node playlist{};
    if (api_->getProperty(ctx, "playlist", MPV_FORMAT_NODE, &playlist) < 0) return false;
    const bool matches = playingEntryId(playlist) == entryId;
    api_->freeNodeContents(&playlist);
    return matches;
  };
  // Event delivery may trail the core. Only publish a snapshot bracketed by the
  // same playing entry ID as the latest accepted loadfile reply.
  if (!matchesPlayingEntry()) return;
  detail::MpvReplayGainMetadata next;
  mpv_node metadata{};
  if (api_->getProperty(ctx, "metadata", MPV_FORMAT_NODE, &metadata) >= 0) {
    // Unlike current-tracks/audio/replaygain-*, metadata doesn't synthesize
    // missing peaks or copy track gain to an untagged album gain field.
    if (metadata.format == MPV_FORMAT_NODE_MAP) {
      const auto& tags = *metadata.u.list;
      for (int i = 0; i < tags.num; ++i) {
        const auto& value = tags.values[i];
        if (value.format == MPV_FORMAT_STRING) next.readTag(QLatin1StringView(tags.keys[i]), value.u.string);
      }
    }
    api_->freeNodeContents(&metadata);
  }
  if (!matchesPlayingEntry()) return;
  setReplayGain(next);
  if (isCurrentEntry(entryId) && startedEntryId_ == entryId && fileLoaded_ && !endReason_) {
    setLoadedLocalAudioPath(requestedLocalAudioPath_);
  }
}

void MpvAudioEngine::setLoadedLocalAudioPath(const QString& path) {
  if (loadedLocalAudioPath_ == path) return;
  loadedLocalAudioPath_ = path;
  emit loadedLocalAudioPathChanged();
}

void MpvAudioEngine::setReplayGain(const detail::MpvReplayGainMetadata& value) {
  if (replayGain_ == value) return;
  replayGain_ = value;
  emit replayGainChanged();
}

void MpvAudioEngine::setBuffering(bool buffering) {
  if (buffering_ == buffering) return;
  buffering_ = buffering;
  emit bufferingChanged(buffering);
}

void MpvAudioEngine::updatePlayingState() {
  const bool nextPlaying = hasActiveFile_ && !paused_ && !idleActive_;
  if (nextPlaying == isPlaying_) return;
  isPlaying_ = nextPlaying;
  emit playingChanged(isPlaying_);
}

} // namespace irisonic
