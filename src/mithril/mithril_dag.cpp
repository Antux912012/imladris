// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "imladris_mithril.h"

#include <glib.h>
#include <openssl/evp.h>

#include <array>
#include <cstdint>
#include <string>
#include <string_view>

namespace {

std::string normalize_code(std::string_view input) {
    std::string out;
    out.reserve(input.size());
    size_t i = 0;
    while (i < input.size()) {
        size_t line_end = input.find('\n', i);
        size_t next_i = (line_end == std::string_view::npos) ? input.size() : (line_end + 1);
        std::string_view line = (line_end == std::string_view::npos)
            ? input.substr(i)
            : input.substr(i, line_end - i);
        if (!line.empty() && line.back() == '\r') {
            line.remove_suffix(1);
        }
        while (!line.empty() && (line.back() == ' ' || line.back() == '\t')) {
            line.remove_suffix(1);
        }
        out.append(line.data(), line.size());
        if (line_end != std::string_view::npos) {
            out.push_back('\n');
        }
        i = next_i;
    }
    return out;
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

} // namespace

extern "C" {

char *mithril_compute_chunk_key(
    const char *language,
    const char *normalized_code,
    const char *upstream_keys_joined,
    const char *env_closure_digest,
    const char *rng_seed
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

        const std::string code = normalize_code(normalized_code ? normalized_code : "");
        const bool hashed_ok =
            hash_length_prefixed(ctx, language ? language : "") &&
            hash_length_prefixed(ctx, code) &&
            hash_length_prefixed(ctx, upstream_keys_joined ? upstream_keys_joined : "") &&
            hash_length_prefixed(ctx, env_closure_digest ? env_closure_digest : "") &&
            hash_length_prefixed(ctx, rng_seed ? rng_seed : "");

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

} // extern "C"
