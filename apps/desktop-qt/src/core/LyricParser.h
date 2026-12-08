#pragma once

#include "core/MusicModels.h"

#include <QString>
#include <QVariantList>
#include <QVector>

namespace irisonic {

class LyricParser {
public:
  static QVector<LyricLine> parse(const QString& mainLrc,
                                  const QString& translatedLrc = {},
                                  const QString& romajiLrc = {},
                                  const QString& wordTimedLrc = {});
  static QVariantList toVariantList(const QVector<LyricLine>& lines);
  static int activeLineIndex(const QVector<LyricLine>& lines, int positionMs);
};

} // namespace irisonic
