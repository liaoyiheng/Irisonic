#include "core/HostCrypto.h"

#include <QCryptographicHash>
#include <QRegularExpression>

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <optional>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <bcrypt.h>
#endif

namespace irisonic {

namespace {

constexpr int kAesBlockSize = 16;

struct AlgHandleGuard {
  BCRYPT_ALG_HANDLE handle = nullptr;
  ~AlgHandleGuard() {
    if (handle != nullptr) BCryptCloseAlgorithmProvider(handle, 0);
  }
};

struct KeyHandleGuard {
  BCRYPT_KEY_HANDLE handle = nullptr;
  ~KeyHandleGuard() {
    if (handle != nullptr) BCryptDestroyKey(handle);
  }
};

struct AesModeSpec {
  bool isEcb = false;
  bool usePadding = true;
};

std::optional<AesModeSpec> resolveAesMode(const QString& mode) {
  const QString upper = mode.trimmed().toUpper();
  if (upper.isEmpty() || upper == QLatin1String("CBC") || upper == QLatin1String("AES-128-CBC")) {
    return AesModeSpec{false, true};
  }
  if (upper == QLatin1String("AES") || upper == QLatin1String("ECB") ||
      upper == QLatin1String("AES-128-ECB")) {
    return AesModeSpec{true, true};
  }
  if (upper.contains(QLatin1String("ECB"))) {
    return AesModeSpec{true, !upper.endsWith(QLatin1String("/NOPADDING"))};
  }
  if (upper.contains(QLatin1String("CBC"))) {
    return AesModeSpec{false, !upper.endsWith(QLatin1String("/NOPADDING"))};
  }
  return std::nullopt;
}

std::optional<QByteArray> decodeBase64Checked(const QString& b64, bool allowEmpty) {
  if (b64.trimmed().isEmpty()) {
    return allowEmpty ? std::optional<QByteArray>(QByteArray{}) : std::nullopt;
  }
  const QByteArray bytes = HostCrypto::base64ToBytes(b64);
  return bytes.isEmpty() ? std::nullopt : std::optional<QByteArray>(bytes);
}

std::array<UCHAR, kAesBlockSize> normalizeIv(const QByteArray& iv) {
  std::array<UCHAR, kAesBlockSize> out{};
  const qsizetype count = std::min<qsizetype>(iv.size(), kAesBlockSize);
  if (count > 0) {
    std::memcpy(out.data(), iv.constData(), static_cast<size_t>(count));
  }
  return out;
}

std::optional<QByteArray> runAesCng(bool encrypt, const QByteArray& input, const QByteArray& key,
                                    const QByteArray& iv, const AesModeSpec& spec) {
  const qsizetype keyLen = key.size();
  if (keyLen != 16 && keyLen != 24 && keyLen != 32) return std::nullopt;
  if (!encrypt && input.isEmpty()) return std::nullopt;
  if (!spec.usePadding && (input.isEmpty() || (input.size() % kAesBlockSize) != 0)) {
    return std::nullopt;
  }

  AlgHandleGuard alg;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg.handle, BCRYPT_AES_ALGORITHM, nullptr, 0))) {
    return std::nullopt;
  }
  const wchar_t* chainMode = spec.isEcb ? BCRYPT_CHAIN_MODE_ECB : BCRYPT_CHAIN_MODE_CBC;
  const ULONG chainBytes = static_cast<ULONG>((std::wcslen(chainMode) + 1) * sizeof(wchar_t));
  if (!BCRYPT_SUCCESS(BCryptSetProperty(
          alg.handle, BCRYPT_CHAINING_MODE,
          reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(chainMode)), chainBytes, 0))) {
    return std::nullopt;
  }

  KeyHandleGuard keyHandle;
  std::vector<UCHAR> keyBuf(key.begin(), key.end());
  if (!BCRYPT_SUCCESS(BCryptGenerateSymmetricKey(
          alg.handle, &keyHandle.handle, nullptr, 0, keyBuf.data(),
          static_cast<ULONG>(keyBuf.size()), 0))) {
    return std::nullopt;
  }

  const ULONG flags = spec.usePadding ? BCRYPT_BLOCK_PADDING : 0;
  UCHAR emptyDummy = 0;
  PUCHAR inPtr = input.isEmpty() ? &emptyDummy
                                 : reinterpret_cast<PUCHAR>(const_cast<char*>(input.constData()));
  const ULONG inLen = static_cast<ULONG>(input.size());
  const ULONG ivLen = spec.isEcb ? 0 : kAesBlockSize;

  auto ivSizeBuf = normalizeIv(iv);
  PUCHAR ivSizePtr = spec.isEcb ? nullptr : ivSizeBuf.data();
  ULONG outSize = 0;
  NTSTATUS st = encrypt
      ? BCryptEncrypt(keyHandle.handle, inPtr, inLen, nullptr, ivSizePtr, ivLen, nullptr, 0, &outSize, flags)
      : BCryptDecrypt(keyHandle.handle, inPtr, inLen, nullptr, ivSizePtr, ivLen, nullptr, 0, &outSize, flags);
  if (!BCRYPT_SUCCESS(st)) return std::nullopt;

  QByteArray output(static_cast<qsizetype>(outSize), '\0');
  auto ivRunBuf = normalizeIv(iv);
  PUCHAR ivRunPtr = spec.isEcb ? nullptr : ivRunBuf.data();
  PUCHAR outPtr = output.isEmpty() ? &emptyDummy : reinterpret_cast<PUCHAR>(output.data());
  ULONG written = 0;
  st = encrypt
      ? BCryptEncrypt(keyHandle.handle, inPtr, inLen, nullptr, ivRunPtr, ivLen, outPtr, outSize, &written, flags)
      : BCryptDecrypt(keyHandle.handle, inPtr, inLen, nullptr, ivRunPtr, ivLen, outPtr, outSize, &written, flags);
  if (!BCRYPT_SUCCESS(st)) return std::nullopt;

  output.resize(static_cast<qsizetype>(written));
  return output;
}

// Lightweight ASN.1 DER parser for RSA PKCS#1 / SPKI / PKCS#8 keys.
struct DerSlice {
  uint8_t tag = 0;
  QByteArrayView value;
};

bool readDerTlv(QByteArrayView& cursor, DerSlice& out) {
  if (cursor.size() < 2) return false;
  out.tag = static_cast<uint8_t>(cursor[0]);
  const uint8_t lenByte = static_cast<uint8_t>(cursor[1]);
  qsizetype offset = 2;
  qsizetype len = 0;

  if ((lenByte & 0x80) == 0) {
    len = lenByte;
  } else {
    const int numLenBytes = lenByte & 0x7F;
    if (numLenBytes <= 0 || numLenBytes > 4 || cursor.size() < offset + numLenBytes) return false;
    for (int i = 0; i < numLenBytes; ++i) {
      len = (len << 8) | static_cast<uint8_t>(cursor[offset + i]);
    }
    offset += numLenBytes;
  }
  if (len < 0 || offset + len > cursor.size()) return false;
  out.value = cursor.sliced(offset, len);
  cursor = cursor.sliced(offset + len);
  return true;
}

QByteArray derIntegerBytes(QByteArrayView raw) {
  qsizetype start = 0;
  while (start + 1 < raw.size() && static_cast<uint8_t>(raw[start]) == 0x00) {
    ++start;
  }
  return QByteArray(raw.data() + start, raw.size() - start);
}

QByteArray decodePemOrBase64(const QString& pemOrBase64) {
  static const QRegularExpression kPemHeaderRe(QStringLiteral(R"(-----(?:BEGIN|END) [^-]+-----)"));
  QString cleaned = pemOrBase64;
  cleaned.remove(kPemHeaderRe);
  return HostCrypto::base64ToBytes(cleaned);
}

struct RsaKeyParts {
  QByteArray modulus;
  QByteArray exponent;
  QByteArray prime1;
  QByteArray prime2;
};

std::optional<RsaKeyParts> parseRsaPublicKeyDer(const QByteArray& der) {
  QByteArrayView cursor(der);
  DerSlice top, first, second;
  if (!readDerTlv(cursor, top) || top.tag != 0x30) return std::nullopt;
  QByteArrayView body = top.value;
  if (!readDerTlv(body, first) || !readDerTlv(body, second)) return std::nullopt;

  auto extractInts = [](const DerSlice& n, const DerSlice& e) -> std::optional<RsaKeyParts> {
    if (n.tag != 0x02 || e.tag != 0x02) return std::nullopt;
    RsaKeyParts parts{derIntegerBytes(n.value), derIntegerBytes(e.value), {}, {}};
    return (!parts.modulus.isEmpty() && !parts.exponent.isEmpty())
        ? std::optional<RsaKeyParts>(std::move(parts))
        : std::nullopt;
  };

  if (first.tag == 0x02 && second.tag == 0x02) return extractInts(first, second);
  if (first.tag == 0x30 && second.tag == 0x03 && second.value.size() >= 2 &&
      static_cast<uint8_t>(second.value[0]) == 0x00) {
    QByteArrayView bitContent = second.value.sliced(1);
    DerSlice innerSeq, modSlice, expSlice;
    if (!readDerTlv(bitContent, innerSeq) || innerSeq.tag != 0x30) return std::nullopt;
    QByteArrayView innerBody = innerSeq.value;
    if (readDerTlv(innerBody, modSlice) && readDerTlv(innerBody, expSlice)) {
      return extractInts(modSlice, expSlice);
    }
  }
  return std::nullopt;
}

std::optional<RsaKeyParts> parsePkcs1PrivateSeq(QByteArrayView seqBody) {
  DerSlice ver, n, e, d, p, q;
  if (!readDerTlv(seqBody, ver) || !readDerTlv(seqBody, n) || !readDerTlv(seqBody, e) ||
      !readDerTlv(seqBody, d) || !readDerTlv(seqBody, p) || !readDerTlv(seqBody, q)) {
    return std::nullopt;
  }
  if (ver.tag != 0x02 || n.tag != 0x02 || e.tag != 0x02 || p.tag != 0x02 || q.tag != 0x02) {
    return std::nullopt;
  }
  RsaKeyParts out{derIntegerBytes(n.value), derIntegerBytes(e.value),
                  derIntegerBytes(p.value), derIntegerBytes(q.value)};
  if (out.modulus.isEmpty() || out.exponent.isEmpty() ||
      out.prime1.isEmpty() || out.prime2.isEmpty()) {
    return std::nullopt;
  }
  return out;
}

std::optional<RsaKeyParts> parseRsaPrivateKeyDer(const QByteArray& der) {
  QByteArrayView cursor(der);
  DerSlice top;
  if (!readDerTlv(cursor, top) || top.tag != 0x30) return std::nullopt;

  QByteArrayView probe = top.value;
  DerSlice first, second, third;
  if (readDerTlv(probe, first) && readDerTlv(probe, second) && readDerTlv(probe, third) &&
      first.tag == 0x02 && second.tag == 0x30 && third.tag == 0x04) {
    QByteArrayView innerCursor = third.value;
    DerSlice innerSeq;
    if (readDerTlv(innerCursor, innerSeq) && innerSeq.tag == 0x30) {
      return parsePkcs1PrivateSeq(innerSeq.value);
    }
    return std::nullopt;
  }
  return parsePkcs1PrivateSeq(top.value);
}

enum class RsaPaddingMode { Pkcs1, OaepSha1, OaepSha256, NoPadding };

RsaPaddingMode resolveRsaPadding(const QString& padding) {
  const QString upper = padding.trimmed().toUpper();
  if (upper == QLatin1String("NOPADDING") || upper == QLatin1String("RSA_NO_PADDING") ||
      upper == QLatin1String("RSA/ECB/NOPADDING")) {
    return RsaPaddingMode::NoPadding;
  }
  if (upper.contains(QLatin1String("OAEP"))) {
    return (upper.contains(QLatin1String("SHA256")) || upper.contains(QLatin1String("SHA-256")))
        ? RsaPaddingMode::OaepSha256
        : RsaPaddingMode::OaepSha1;
  }
  return RsaPaddingMode::Pkcs1;
}

std::vector<UCHAR> buildRsaKeyBlob(const RsaKeyParts& key, bool isPrivate) {
  BCRYPT_RSAKEY_BLOB header{};
  header.Magic = isPrivate ? BCRYPT_RSAPRIVATE_MAGIC : BCRYPT_RSAPUBLIC_MAGIC;
  header.BitLength = static_cast<ULONG>(key.modulus.size() * 8);
  header.cbPublicExp = static_cast<ULONG>(key.exponent.size());
  header.cbModulus = static_cast<ULONG>(key.modulus.size());
  header.cbPrime1 = isPrivate ? static_cast<ULONG>(key.prime1.size()) : 0;
  header.cbPrime2 = isPrivate ? static_cast<ULONG>(key.prime2.size()) : 0;

  const size_t total = sizeof(header) + header.cbPublicExp + header.cbModulus +
                       header.cbPrime1 + header.cbPrime2;
  std::vector<UCHAR> blob(total);
  size_t pos = 0;
  auto appendBytes = [&](const void* src, size_t n) {
    if (n > 0) {
      std::memcpy(blob.data() + pos, src, n);
      pos += n;
    }
  };
  appendBytes(&header, sizeof(header));
  appendBytes(key.exponent.constData(), header.cbPublicExp);
  appendBytes(key.modulus.constData(), header.cbModulus);
  if (isPrivate) {
    appendBytes(key.prime1.constData(), header.cbPrime1);
    appendBytes(key.prime2.constData(), header.cbPrime2);
  }
  return blob;
}

std::optional<QByteArray> runRsaCng(bool encrypt, const RsaKeyParts& keyParts,
                                    const QByteArray& rawInput, RsaPaddingMode padMode) {
  AlgHandleGuard alg;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg.handle, BCRYPT_RSA_ALGORITHM, nullptr, 0))) {
    return std::nullopt;
  }
  auto blob = buildRsaKeyBlob(keyParts, !encrypt);
  KeyHandleGuard keyHandle;
  const wchar_t* blobType = encrypt ? BCRYPT_RSAPUBLIC_BLOB : BCRYPT_RSAPRIVATE_BLOB;
  if (!BCRYPT_SUCCESS(BCryptImportKeyPair(
          alg.handle, nullptr, blobType, &keyHandle.handle,
          blob.data(), static_cast<ULONG>(blob.size()), 0))) {
    return std::nullopt;
  }

  QByteArray input = rawInput;
  const qsizetype cbModulus = keyParts.modulus.size();
  if (padMode == RsaPaddingMode::NoPadding) {
    if (input.size() > cbModulus) return std::nullopt;
    if (input.size() < cbModulus) {
      QByteArray padded(cbModulus - input.size(), '\0');
      padded.append(input);
      input = std::move(padded);
    }
  }

  BCRYPT_OAEP_PADDING_INFO oaepInfo{};
  void* paddingInfo = nullptr;
  ULONG flags = 0;
  if (padMode == RsaPaddingMode::Pkcs1) {
    flags = BCRYPT_PAD_PKCS1;
  } else if (padMode == RsaPaddingMode::OaepSha1 || padMode == RsaPaddingMode::OaepSha256) {
    oaepInfo.pszAlgId = (padMode == RsaPaddingMode::OaepSha256)
        ? BCRYPT_SHA256_ALGORITHM
        : BCRYPT_SHA1_ALGORITHM;
    paddingInfo = &oaepInfo;
    flags = BCRYPT_PAD_OAEP;
  }

  UCHAR emptyDummy = 0;
  PUCHAR inPtr = input.isEmpty() ? &emptyDummy
                                 : reinterpret_cast<PUCHAR>(const_cast<char*>(input.constData()));
  const ULONG inLen = static_cast<ULONG>(input.size());
  ULONG outSize = 0;
  NTSTATUS st = encrypt
      ? BCryptEncrypt(keyHandle.handle, inPtr, inLen, paddingInfo, nullptr, 0, nullptr, 0, &outSize, flags)
      : BCryptDecrypt(keyHandle.handle, inPtr, inLen, paddingInfo, nullptr, 0, nullptr, 0, &outSize, flags);
  if (!BCRYPT_SUCCESS(st)) return std::nullopt;

  QByteArray output(static_cast<qsizetype>(outSize), '\0');
  PUCHAR outPtr = output.isEmpty() ? &emptyDummy : reinterpret_cast<PUCHAR>(output.data());
  ULONG written = 0;
  st = encrypt
      ? BCryptEncrypt(keyHandle.handle, inPtr, inLen, paddingInfo, nullptr, 0, outPtr, outSize, &written, flags)
      : BCryptDecrypt(keyHandle.handle, inPtr, inLen, paddingInfo, nullptr, 0, outPtr, outSize, &written, flags);
  if (!BCRYPT_SUCCESS(st)) return std::nullopt;

  output.resize(static_cast<qsizetype>(written));
  return output;
}

} // namespace

QString HostCrypto::md5Hex(const QString& input) {
  return QString::fromLatin1(
      QCryptographicHash::hash(input.toUtf8(), QCryptographicHash::Md5).toHex());
}

QString HostCrypto::sha1Hex(const QString& input) {
  return QString::fromLatin1(
      QCryptographicHash::hash(input.toUtf8(), QCryptographicHash::Sha1).toHex());
}

QString HostCrypto::btoa(const QString& latin1Input) {
  QByteArray bytes;
  bytes.reserve(latin1Input.size());
  for (const QChar ch : latin1Input) {
    const ushort code = ch.unicode();
    bytes.append(static_cast<char>(code <= 0xFF ? code : 0x3F));
  }
  return bytesToBase64(bytes);
}

QString HostCrypto::atob(const QString& base64Input) {
  const QByteArray bytes = base64ToBytes(base64Input);
  if (bytes.isEmpty() && !base64Input.trimmed().isEmpty()) return {};
  return QString::fromLatin1(bytes);
}

QString HostCrypto::utf8ToBase64(const QString& input) {
  return bytesToBase64(input.toUtf8());
}

QByteArray HostCrypto::base64ToBytes(const QString& base64Input) {
  QByteArray cleaned;
  cleaned.reserve(base64Input.size());
  for (const QChar ch : base64Input) {
    if (ch.isSpace()) continue;
    const ushort code = ch.unicode();
    if (code > 0x7F) return {};
    cleaned.append(static_cast<char>(code));
  }
  if (cleaned.isEmpty() || (cleaned.size() % 4) == 1) return {};
  if (const qsizetype mod = cleaned.size() % 4; mod != 0) {
    cleaned.append(4 - mod, '=');
  }
  const auto decoded = QByteArray::fromBase64Encoding(
      cleaned, QByteArray::Base64Encoding | QByteArray::AbortOnBase64DecodingErrors);
  return decoded.decodingStatus == QByteArray::Base64DecodingStatus::Ok
      ? decoded.decoded
      : QByteArray{};
}

QString HostCrypto::bytesToBase64(const QByteArray& bytes) {
  return QString::fromLatin1(bytes.toBase64());
}

QString HostCrypto::aesEncryptBase64(const QString& dataBase64, const QString& keyBase64,
                                     const QString& ivBase64, const QString& mode) {
  const auto data = decodeBase64Checked(dataBase64, true);
  const auto key = decodeBase64Checked(keyBase64, false);
  const auto spec = resolveAesMode(mode);
  if (!data.has_value() || !key.has_value() || !spec.has_value()) return {};
  const QByteArray iv = ivBase64.trimmed().isEmpty() ? QByteArray{} : base64ToBytes(ivBase64);
  const auto out = runAesCng(true, *data, *key, iv, *spec);
  return out.has_value() ? bytesToBase64(*out) : QString{};
}

QString HostCrypto::aesDecryptUtf8(const QString& cipherBase64, const QString& keyBase64,
                                   const QString& ivBase64, const QString& mode) {
  const auto cipher = decodeBase64Checked(cipherBase64, false);
  const auto key = decodeBase64Checked(keyBase64, false);
  const auto spec = resolveAesMode(mode);
  if (!cipher.has_value() || !key.has_value() || !spec.has_value()) return {};
  const QByteArray iv = ivBase64.trimmed().isEmpty() ? QByteArray{} : base64ToBytes(ivBase64);
  const auto out = runAesCng(false, *cipher, *key, iv, *spec);
  return out.has_value() ? QString::fromUtf8(*out) : QString{};
}

QString HostCrypto::rsaEncryptBase64(const QString& dataBase64, const QString& pemPublicKey,
                                     const QString& padding) {
  const auto data = decodeBase64Checked(dataBase64, true);
  const QByteArray der = decodePemOrBase64(pemPublicKey);
  if (!data.has_value() || der.isEmpty()) return {};
  const auto pub = parseRsaPublicKeyDer(der);
  if (!pub.has_value()) return {};
  const auto out = runRsaCng(true, *pub, *data, resolveRsaPadding(padding));
  return out.has_value() ? bytesToBase64(*out) : QString{};
}

QString HostCrypto::rsaDecryptBase64(const QString& cipherBase64, const QString& pemPrivateKey,
                                     const QString& padding) {
  const auto cipher = decodeBase64Checked(cipherBase64, false);
  const QByteArray der = decodePemOrBase64(pemPrivateKey);
  if (!cipher.has_value() || der.isEmpty()) return {};
  const auto priv = parseRsaPrivateKeyDer(der);
  if (!priv.has_value()) return {};
  const auto out = runRsaCng(false, *priv, *cipher, resolveRsaPadding(padding));
  return out.has_value() ? bytesToBase64(*out) : QString{};
}

} // namespace irisonic
