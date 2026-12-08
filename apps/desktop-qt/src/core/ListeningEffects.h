#pragma once

#include <QDebug>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QList>

#include <algorithm>
#include <array>
#include <cmath>

namespace irisonic::audioFxDetail {

enum class ListeningDynamics { None, Voice, Speech, Night };
enum class ListeningSpace { None, Crossfeed, Room, Hall };

struct ListeningEffect {
  QString id;
  QString category;
  QString name;
  QString description;
  std::array<double, 10> gains{};
  double width = 1.0;
  ListeningDynamics dynamics = ListeningDynamics::None;
  ListeningSpace space = ListeningSpace::None;
};

inline constexpr double kMinRatio = 0.5;
inline constexpr double kMaxRatio = 2.0;

inline ListeningDynamics parseListeningDynamics(const QString& value) {
  if (value == QLatin1String("voice")) return ListeningDynamics::Voice;
  if (value == QLatin1String("speech")) return ListeningDynamics::Speech;
  if (value == QLatin1String("night")) return ListeningDynamics::Night;
  return ListeningDynamics::None;
}

inline ListeningSpace parseListeningSpace(const QString& value) {
  if (value == QLatin1String("crossfeed")) return ListeningSpace::Crossfeed;
  if (value == QLatin1String("room")) return ListeningSpace::Room;
  if (value == QLatin1String("hall")) return ListeningSpace::Hall;
  return ListeningSpace::None;
}

inline const QList<ListeningEffect>& listeningEffectCatalog() {
  static const auto catalog = [] {
    const ListeningEffect original{QStringLiteral("original"), QStringLiteral("original"),
                                   QStringLiteral("原声"), QStringLiteral("不使用听感音效")};
    QList<ListeningEffect> entries;
    QFile file(QStringLiteral(":/irisonic/audio/listening-effects.json"));
    if (!file.open(QIODevice::ReadOnly)) {
      qWarning("Could not open bundled listening effects");
      return QList<ListeningEffect>{original};
    }
    const auto root = QJsonDocument::fromJson(file.readAll()).object();
    const int version = root.value(QStringLiteral("schema_version")).toInt();
    if (version != 1 && version != 2) {
      qWarning("Unsupported bundled listening effects schema");
      return QList<ListeningEffect>{original};
    }
    for (const auto& item : root.value(QStringLiteral("effects")).toArray()) {
      const auto data = item.toObject();
      ListeningEffect effect{data.value(QStringLiteral("id")).toString(),
                             data.value(QStringLiteral("category")).toString(),
                             data.value(QStringLiteral("name")).toString(),
                             data.value(QStringLiteral("description")).toString()};
      const auto width = data.value(QStringLiteral("stereo_width_ratio")).toDouble(0.0);
      const auto gains = data.value(QStringLiteral("graphic_gains_db")).toArray();
      if (effect.id.isEmpty() || effect.category.isEmpty() || effect.name.isEmpty() || effect.description.isEmpty() ||
          !(width >= kMinRatio && width <= kMaxRatio) || gains.size() != qsizetype(effect.gains.size())) continue;
      const bool validGains = std::all_of(gains.cbegin(), gains.cend(), [](const auto& value) {
        return value.isDouble() && std::abs(value.toDouble()) <= 12.0;
      });
      if (!validGains) continue;
      std::transform(gains.cbegin(), gains.cend(), effect.gains.begin(), [](const auto& value) { return value.toDouble(); });
      effect.width = width;
      if (effect.id == original.id) {
        effect.category = original.category;
        effect.gains = {};
        effect.width = 1.0;
      } else if (version == 2) {
        effect.dynamics = parseListeningDynamics(data.value(QStringLiteral("dynamics")).toString());
        effect.space = parseListeningSpace(data.value(QStringLiteral("space")).toString());
      } else {
        effect.category = QStringLiteral("legacy");
      }
      entries.append(std::move(effect));
    }
    if (std::none_of(entries.cbegin(), entries.cend(), [&original](const auto& entry) { return entry.id == original.id; })) {
      entries.prepend(original);
    }
    return entries;
  }();
  return catalog;
}

inline const ListeningEffect* findListeningEffect(const QString& id) {
  const auto& catalog = listeningEffectCatalog();
  const auto it = std::find_if(catalog.cbegin(), catalog.cend(), [&id](const auto& entry) { return entry.id == id; });
  return it == catalog.cend() ? nullptr : &*it;
}

} // namespace irisonic::audioFxDetail
