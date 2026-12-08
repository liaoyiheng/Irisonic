#pragma once

#include <QByteArray>
#include <QString>

namespace irisonic {

class HostCrypto {
public:
  static QString md5Hex(const QString& input);
  static QString sha1Hex(const QString& input);
  static QString btoa(const QString& latin1Input);
  static QString atob(const QString& base64Input);
  static QString utf8ToBase64(const QString& input);
  static QByteArray base64ToBytes(const QString& base64Input);
  static QString bytesToBase64(const QByteArray& bytes);

  static QString aesEncryptBase64(const QString& dataBase64,
                                  const QString& keyBase64,
                                  const QString& ivBase64,
                                  const QString& mode);
  static QString aesDecryptUtf8(const QString& cipherBase64,
                                const QString& keyBase64,
                                const QString& ivBase64,
                                const QString& mode);

  static QString rsaEncryptBase64(const QString& dataBase64,
                                  const QString& pemPublicKey,
                                  const QString& padding);
  static QString rsaDecryptBase64(const QString& cipherBase64,
                                  const QString& pemPrivateKey,
                                  const QString& padding);
};

} // namespace irisonic
