#ifndef RUNNER_CRYPTO_H_
#define RUNNER_CRYPTO_H_

#include <optional>
#include <string>

// The encryption of reminders, with what Windows has built in. Every platform
// does the same; docs/security.md describes it. Keys and encrypted data are
// Base64, and functions return nothing if they fail.
namespace crypto {

struct PasswordKeys {
  std::string login, wrap;
};
std::optional<PasswordKeys> Derive(const std::string& username,
                                   const std::string& password);

std::optional<std::string> NewKey();
std::optional<std::string> Seal(const std::string& key,
                                const std::string& text);
std::optional<std::string> Open(const std::string& key,
                                const std::string& sealed);

// The same for keys, which are bytes rather than text.
std::optional<std::string> Wrap(const std::string& wrap_key,
                                const std::string& key);
std::optional<std::string> Unwrap(const std::string& wrap_key,
                                  const std::string& wrapped);

}  // namespace crypto

#endif  // RUNNER_CRYPTO_H_
