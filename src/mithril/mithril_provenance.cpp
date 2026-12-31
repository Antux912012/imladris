// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "imladris_mithril.h"

#include <fcntl.h>
#include <glib.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <sys/stat.h>
#include <unistd.h>

#include <array>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

namespace {

void set_error(char **error_out, const std::string &msg) {
    if (error_out != nullptr) {
        g_clear_pointer(error_out, g_free);
        *error_out = g_strdup(msg.c_str());
    }
}

int noop_password_cb(char *, int, int, void *) {
    return 0;
}

bool hash_length_prefixed(EVP_MD_CTX *ctx, std::string_view field) {
    const uint64_t len = static_cast<uint64_t>(field.size());
    std::array<unsigned char, 8> le_len{};
    for (size_t i = 0; i < 8; ++i) {
        le_len[i] = static_cast<unsigned char>((len >> (i * 8)) & 0xFFU);
    }
    if (EVP_DigestUpdate(ctx, le_len.data(), le_len.size()) != 1) {
        return false;
    }
    if (!field.empty() && EVP_DigestUpdate(ctx, field.data(), field.size()) != 1) {
        return false;
    }
    return true;
}

std::string to_lower_hex(const unsigned char *digest, unsigned int digest_len) {
    static constexpr char kHex[] = "0123456789abcdef";
    std::string hex;
    hex.resize(static_cast<size_t>(digest_len) * 2);
    for (unsigned int i = 0; i < digest_len; ++i) {
        hex[i * 2] = kHex[(digest[i] >> 4) & 0x0FU];
        hex[i * 2 + 1] = kHex[digest[i] & 0x0FU];
    }
    return hex;
}

bool hex_to_bytes(std::string_view hex, std::vector<unsigned char> &out) {
    if (hex.size() != 64) {
        return false;
    }
    auto nibble = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    out.resize(32);
    for (size_t i = 0; i < 32; ++i) {
        const int hi = nibble(hex[i * 2]);
        const int lo = nibble(hex[i * 2 + 1]);
        if (hi < 0 || lo < 0) {
            return false;
        }
        out[i] = static_cast<unsigned char>((hi << 4) | lo);
    }
    return true;
}

bool ensure_parent_dir(const char *path) {
    gchar *dir = g_path_get_dirname(path);
    const int rc = g_mkdir_with_parents(dir, 0700);
    g_free(dir);
    return rc == 0;
}

} // namespace

extern "C" {

bool mithril_ed25519_ensure_keypair(
    const char *priv_pem_path,
    const char *pub_pem_path,
    char **error_out
) {
    try {
        if (priv_pem_path == nullptr || pub_pem_path == nullptr ||
            priv_pem_path[0] == '\0' || pub_pem_path[0] == '\0') {
            set_error(error_out, "Keypair paths must not be empty.");
            return false;
        }

        const bool priv_exists = g_file_test(priv_pem_path, G_FILE_TEST_IS_REGULAR);
        const bool pub_exists = g_file_test(pub_pem_path, G_FILE_TEST_IS_REGULAR);
        if (priv_exists && pub_exists) {
            return true;
        }

        if (!ensure_parent_dir(priv_pem_path) || !ensure_parent_dir(pub_pem_path)) {
            set_error(error_out, "Failed to create keypair parent directory.");
            return false;
        }

        EVP_PKEY_CTX *pctx = EVP_PKEY_CTX_new_id(EVP_PKEY_ED25519, nullptr);
        if (pctx == nullptr) {
            set_error(error_out, "OpenSSL EVP_PKEY_CTX_new_id failed.");
            return false;
        }
        EVP_PKEY *pkey = nullptr;
        if (EVP_PKEY_keygen_init(pctx) != 1 || EVP_PKEY_keygen(pctx, &pkey) != 1) {
            EVP_PKEY_CTX_free(pctx);
            set_error(error_out, "OpenSSL Ed25519 key generation failed.");
            return false;
        }
        EVP_PKEY_CTX_free(pctx);

        int priv_fd = ::open(priv_pem_path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
        if (priv_fd < 0) {
            EVP_PKEY_free(pkey);
            set_error(error_out, std::string("Cannot create private key securely: ") + std::strerror(errno));
            return false;
        }
        (void)::fchmod(priv_fd, 0600);
        FILE *priv_fp = ::fdopen(priv_fd, "wb");
        if (priv_fp == nullptr) {
            ::close(priv_fd);
            ::unlink(priv_pem_path);
            EVP_PKEY_free(pkey);
            set_error(error_out, "fdopen failed for private key.");
            return false;
        }
        const int priv_ok = PEM_write_PrivateKey(priv_fp, pkey, nullptr, nullptr, 0, nullptr, nullptr);
        const int priv_close = std::fclose(priv_fp);
        if (priv_ok != 1 || priv_close != 0) {
            ::unlink(priv_pem_path);
            EVP_PKEY_free(pkey);
            set_error(error_out, "PEM_write_PrivateKey failed.");
            return false;
        }

        int pub_fd = ::open(pub_pem_path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0644);
        if (pub_fd < 0) {
            ::unlink(priv_pem_path);
            EVP_PKEY_free(pkey);
            set_error(error_out, std::string("Cannot create public key: ") + std::strerror(errno));
            return false;
        }
        FILE *pub_fp = ::fdopen(pub_fd, "wb");
        if (pub_fp == nullptr) {
            ::close(pub_fd);
            ::unlink(priv_pem_path);
            ::unlink(pub_pem_path);
            EVP_PKEY_free(pkey);
            set_error(error_out, "fdopen failed for public key.");
            return false;
        }
        const int pub_ok = PEM_write_PUBKEY(pub_fp, pkey);
        const int pub_close = std::fclose(pub_fp);
        EVP_PKEY_free(pkey);
        if (pub_ok != 1 || pub_close != 0) {
            ::unlink(priv_pem_path);
            ::unlink(pub_pem_path);
            set_error(error_out, "PEM_write_PUBKEY failed.");
            return false;
        }

        return true;
    } catch (...) {
        set_error(error_out, "Unexpected C++ exception in mithril_ed25519_ensure_keypair.");
        return false;
    }
}

char *mithril_compute_merkle_root(
    const char *manuscript_sha256,
    const char *inputs_manifest_json,
    const char *env_manifest_json,
    const char *outputs_manifest_json,
    const char *ai_claims_json,
    const char *timestamp_utc
) {
    try {
        EVP_MD_CTX *ctx = EVP_MD_CTX_new();
        if (ctx == nullptr) {
            return nullptr;
        }
        if (EVP_DigestInit_ex(ctx, EVP_sha256(), nullptr) != 1) {
            EVP_MD_CTX_free(ctx);
            return nullptr;
        }

        const bool hashed_ok =
            hash_length_prefixed(ctx, "imladris-provenance/v3") &&
            hash_length_prefixed(ctx, manuscript_sha256 ? manuscript_sha256 : "") &&
            hash_length_prefixed(ctx, inputs_manifest_json ? inputs_manifest_json : "[]") &&
            hash_length_prefixed(ctx, env_manifest_json ? env_manifest_json : "{}") &&
            hash_length_prefixed(ctx, outputs_manifest_json ? outputs_manifest_json : "[]") &&
            hash_length_prefixed(ctx, ai_claims_json ? ai_claims_json : "[]") &&
            hash_length_prefixed(ctx, timestamp_utc ? timestamp_utc : "");

        unsigned char digest[EVP_MAX_MD_SIZE];
        unsigned int digest_len = 0;
        const int ok = hashed_ok ? EVP_DigestFinal_ex(ctx, digest, &digest_len) : 0;
        EVP_MD_CTX_free(ctx);
        if (ok != 1) {
            return nullptr;
        }
        const std::string hex = to_lower_hex(digest, digest_len);
        return g_strdup(hex.c_str());
    } catch (...) {
        return nullptr;
    }
}

char *mithril_ed25519_sign_hex(
    const char *priv_pem_path,
    const char *merkle_root_hex,
    char **error_out
) {
    try {
        std::vector<unsigned char> msg;
        if (priv_pem_path == nullptr || merkle_root_hex == nullptr || !hex_to_bytes(merkle_root_hex, msg)) {
            set_error(error_out, "Invalid private key path or 64-char hex merkle root.");
            return nullptr;
        }

        FILE *fp = std::fopen(priv_pem_path, "rb");
        if (fp == nullptr) {
            set_error(error_out, std::string("Cannot open private key: ") + std::strerror(errno));
            return nullptr;
        }
        EVP_PKEY *pkey = PEM_read_PrivateKey(fp, nullptr, noop_password_cb, nullptr);
        std::fclose(fp);
        if (pkey == nullptr || EVP_PKEY_base_id(pkey) != EVP_PKEY_ED25519) {
            if (pkey) EVP_PKEY_free(pkey);
            set_error(error_out, "Failed to parse Ed25519 private key PEM.");
            return nullptr;
        }

        EVP_MD_CTX *ctx = EVP_MD_CTX_new();
        if (ctx == nullptr || EVP_DigestSignInit(ctx, nullptr, nullptr, nullptr, pkey) != 1) {
            if (ctx) EVP_MD_CTX_free(ctx);
            EVP_PKEY_free(pkey);
            set_error(error_out, "EVP_DigestSignInit failed.");
            return nullptr;
        }

        size_t sig_len = 0;
        if (EVP_DigestSign(ctx, nullptr, &sig_len, msg.data(), msg.size()) != 1) {
            EVP_MD_CTX_free(ctx);
            EVP_PKEY_free(pkey);
            set_error(error_out, "EVP_DigestSign sizing failed.");
            return nullptr;
        }
        std::vector<unsigned char> sig(sig_len);
        const int ok = EVP_DigestSign(ctx, sig.data(), &sig_len, msg.data(), msg.size());
        EVP_MD_CTX_free(ctx);
        EVP_PKEY_free(pkey);
        if (ok != 1) {
            set_error(error_out, "EVP_DigestSign failed.");
            return nullptr;
        }
        return g_base64_encode(sig.data(), sig_len);
    } catch (...) {
        set_error(error_out, "Unexpected C++ exception in mithril_ed25519_sign_hex.");
        return nullptr;
    }
}

bool mithril_ed25519_verify_hex(
    const char *pub_pem_path,
    const char *merkle_root_hex,
    const char *signature_b64,
    char **error_out
) {
    try {
        std::vector<unsigned char> msg;
        if (pub_pem_path == nullptr || merkle_root_hex == nullptr || signature_b64 == nullptr ||
            !hex_to_bytes(merkle_root_hex, msg)) {
            set_error(error_out, "Invalid public key path, merkle root, or signature.");
            return false;
        }

        gsize sig_len = 0;
        guchar *sig = g_base64_decode(signature_b64, &sig_len);
        if (sig == nullptr || sig_len == 0) {
            g_free(sig);
            set_error(error_out, "Base64 signature decoding failed.");
            return false;
        }

        FILE *fp = std::fopen(pub_pem_path, "rb");
        if (fp == nullptr) {
            g_free(sig);
            set_error(error_out, std::string("Cannot open public key: ") + std::strerror(errno));
            return false;
        }
        EVP_PKEY *pkey = PEM_read_PUBKEY(fp, nullptr, noop_password_cb, nullptr);
        std::fclose(fp);
        if (pkey == nullptr || EVP_PKEY_base_id(pkey) != EVP_PKEY_ED25519) {
            if (pkey) EVP_PKEY_free(pkey);
            g_free(sig);
            set_error(error_out, "Failed to parse Ed25519 public key PEM.");
            return false;
        }

        EVP_MD_CTX *ctx = EVP_MD_CTX_new();
        if (ctx == nullptr || EVP_DigestVerifyInit(ctx, nullptr, nullptr, nullptr, pkey) != 1) {
            if (ctx) EVP_MD_CTX_free(ctx);
            EVP_PKEY_free(pkey);
            g_free(sig);
            set_error(error_out, "EVP_DigestVerifyInit failed.");
            return false;
        }

        const int ok = EVP_DigestVerify(ctx, sig, sig_len, msg.data(), msg.size());
        EVP_MD_CTX_free(ctx);
        EVP_PKEY_free(pkey);
        g_free(sig);
        if (ok != 1) {
            set_error(error_out, "Ed25519 signature verification failed.");
            return false;
        }
        return true;
    } catch (...) {
        set_error(error_out, "Unexpected C++ exception in mithril_ed25519_verify_hex.");
        return false;
    }
}

} // extern "C"
