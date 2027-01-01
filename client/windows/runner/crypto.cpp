#include "crypto.h"

#include <windows.h>

#include <bcrypt.h>
#include <wincrypt.h>

namespace crypto {
namespace {

constexpr ULONGLONG kIterations = 600000;
constexpr ULONG kKeySize = 32, kNonceSize = 12, kTagSize = 16;

UCHAR* Bytes(const std::string& s) {
  return reinterpret_cast<UCHAR*>(const_cast<char*>(s.data()));
}
ULONG Size(const std::string& s) { return static_cast<ULONG>(s.size()); }

std::string ToBase64(const std::string& bytes) {
  constexpr DWORD kFlags = CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF;
  DWORD size = 0;
  ::CryptBinaryToStringA(Bytes(bytes), Size(bytes), kFlags, nullptr, &size);
  std::string text(size, '\0');
  ::CryptBinaryToStringA(Bytes(bytes), Size(bytes), kFlags, text.data(), &size);
  text.resize(size);
  return text;
}

std::optional<std::string> FromBase64(const std::string& text) {
  DWORD size = 0;
  if (!::CryptStringToBinaryA(text.data(), Size(text), CRYPT_STRING_BASE64,
                              nullptr, &size, nullptr, nullptr)) {
    return std::nullopt;
  }
  std::string bytes(size, '\0');
  if (!::CryptStringToBinaryA(text.data(), Size(text), CRYPT_STRING_BASE64,
                              Bytes(bytes), &size, nullptr, nullptr)) {
    return std::nullopt;
  }
  bytes.resize(size);
  return bytes;
}

// AES-256-GCM. |tag| is written when encrypting and checked when decrypting.
std::optional<std::string> Gcm(bool encrypt, const std::string& key,
                               const std::string& nonce, const std::string& in,
                               std::string& tag) {
  if (key.size() != kKeySize) return std::nullopt;
  BCRYPT_KEY_HANDLE handle = nullptr;
  if (!BCRYPT_SUCCESS(::BCryptGenerateSymmetricKey(
          BCRYPT_AES_GCM_ALG_HANDLE, &handle, nullptr, 0, Bytes(key), Size(key),
          0))) {
    return std::nullopt;
  }
  BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info;
  BCRYPT_INIT_AUTH_MODE_INFO(info);
  info.pbNonce = Bytes(nonce);
  info.cbNonce = Size(nonce);
  info.pbTag = Bytes(tag);
  info.cbTag = Size(tag);
  std::string out(in.size(), '\0');
  ULONG written = 0;
  NTSTATUS status = (encrypt ? ::BCryptEncrypt : ::BCryptDecrypt)(
      handle, Bytes(in), Size(in), &info, nullptr, 0, Bytes(out), Size(out),
      &written, 0);
  ::BCryptDestroyKey(handle);
  if (!BCRYPT_SUCCESS(status)) return std::nullopt;
  return out;
}

std::optional<std::string> Encrypt(const std::string& key,
                                   const std::string& bytes) {
  std::string nonce(kNonceSize, '\0'), tag(kTagSize, '\0');
  if (!BCRYPT_SUCCESS(::BCryptGenRandom(nullptr, Bytes(nonce), kNonceSize,
                                        BCRYPT_USE_SYSTEM_PREFERRED_RNG))) {
    return std::nullopt;
  }
  auto raw = FromBase64(key);
  if (!raw) return std::nullopt;
  auto out = Gcm(true, *raw, nonce, bytes, tag);
  if (!out) return std::nullopt;
  return ToBase64(nonce + *out + tag);
}

std::optional<std::string> Decrypt(const std::string& key,
                                   const std::string& sealed) {
  auto raw = FromBase64(key), all = FromBase64(sealed);
  if (!raw || !all || all->size() < kNonceSize + kTagSize) return std::nullopt;
  std::string tag = all->substr(all->size() - kTagSize);
  return Gcm(false, *raw, all->substr(0, kNonceSize),
             all->substr(kNonceSize, all->size() - kNonceSize - kTagSize), tag);
}

std::optional<std::string> Hmac(const std::string& key,
                                const std::string& text) {
  std::string out(kKeySize, '\0');
  if (!BCRYPT_SUCCESS(::BCryptHash(BCRYPT_HMAC_SHA256_ALG_HANDLE, Bytes(key),
                                   Size(key), Bytes(text), Size(text),
                                   Bytes(out), Size(out)))) {
    return std::nullopt;
  }
  return ToBase64(out);
}

}  // namespace

std::optional<PasswordKeys> Derive(const std::string& username,
                                   const std::string& password) {
  std::string salt = "reminders:" + username, master(kKeySize, '\0');
  if (!BCRYPT_SUCCESS(::BCryptDeriveKeyPBKDF2(
          BCRYPT_HMAC_SHA256_ALG_HANDLE, Bytes(password), Size(password),
          Bytes(salt), Size(salt), kIterations, Bytes(master), Size(master),
          0))) {
    return std::nullopt;
  }
  auto login = Hmac(master, "login"), wrap = Hmac(master, "wrap");
  if (!login || !wrap) return std::nullopt;
  return PasswordKeys{*login, *wrap};
}

std::optional<std::string> NewKey() {
  std::string key(kKeySize, '\0');
  if (!BCRYPT_SUCCESS(::BCryptGenRandom(nullptr, Bytes(key), kKeySize,
                                        BCRYPT_USE_SYSTEM_PREFERRED_RNG))) {
    return std::nullopt;
  }
  return ToBase64(key);
}

std::optional<std::string> Seal(const std::string& key,
                                const std::string& text) {
  return Encrypt(key, text);
}

std::optional<std::string> Open(const std::string& key,
                                const std::string& sealed) {
  return Decrypt(key, sealed);
}

std::optional<std::string> Wrap(const std::string& wrap_key,
                                const std::string& key) {
  auto raw = FromBase64(key);
  return raw ? Encrypt(wrap_key, *raw) : std::nullopt;
}

std::optional<std::string> Unwrap(const std::string& wrap_key,
                                  const std::string& wrapped) {
  auto key = Decrypt(wrap_key, wrapped);
  if (!key || key->size() != kKeySize) return std::nullopt;
  return ToBase64(*key);
}

}  // namespace crypto
