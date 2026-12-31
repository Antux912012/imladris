// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "imladris_mithril.h"

#include <glib.h>

#include <algorithm>
#include <cstdint>
#include <cstring>

namespace {

bool decode_utf8_scalar(const unsigned char *s, size_t len, size_t pos, uint32_t &cp, size_t &consumed) {
    if (pos >= len) {
        return false;
    }
    const unsigned char b0 = s[pos];
    if (b0 < 0x80) {
        cp = b0;
        consumed = 1;
        return true;
    }
    if ((b0 & 0xE0) == 0xC0 && pos + 1 < len) {
        const unsigned char b1 = s[pos + 1];
        if ((b1 & 0xC0) == 0x80) {
            uint32_t v = ((b0 & 0x1FU) << 6) | (b1 & 0x3FU);
            if (v >= 0x80) {
                cp = v;
                consumed = 2;
                return true;
            }
        }
    } else if ((b0 & 0xF0) == 0xE0 && pos + 2 < len) {
        const unsigned char b1 = s[pos + 1];
        const unsigned char b2 = s[pos + 2];
        if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80) {
            uint32_t v = ((b0 & 0x0FU) << 12) | ((b1 & 0x3FU) << 6) | (b2 & 0x3FU);
            if (v >= 0x800 && !(v >= 0xD800 && v <= 0xDFFF)) {
                cp = v;
                consumed = 3;
                return true;
            }
        }
    } else if ((b0 & 0xF8) == 0xF0 && pos + 3 < len) {
        const unsigned char b1 = s[pos + 1];
        const unsigned char b2 = s[pos + 2];
        const unsigned char b3 = s[pos + 3];
        if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80 && (b3 & 0xC0) == 0x80) {
            uint32_t v = ((b0 & 0x07U) << 18) | ((b1 & 0x3FU) << 12) | ((b2 & 0x3FU) << 6) | (b3 & 0x3FU);
            if (v >= 0x10000 && v <= 0x10FFFF) {
                cp = v;
                consumed = 4;
                return true;
            }
        }
    }
    cp = 0xFFFD;
    consumed = 1;
    return true;
}

} // namespace

extern "C" {

void mithril_free(void *ptr) {
    g_free(ptr);
}

int32_t mithril_utf8_byte_to_utf16_col(const char *line_utf8, int32_t byte_offset) {
    try {
        if (line_utf8 == nullptr || byte_offset <= 0) {
            return 0;
        }
        const size_t total_len = std::strlen(line_utf8);
        const size_t target = std::min(static_cast<size_t>(byte_offset), total_len);
        const auto *bytes = reinterpret_cast<const unsigned char *>(line_utf8);

        size_t pos = 0;
        int32_t utf16_col = 0;
        while (pos < target) {
            uint32_t cp = 0;
            size_t consumed = 0;
            if (!decode_utf8_scalar(bytes, total_len, pos, cp, consumed)) {
                break;
            }
            if (pos + consumed > target) {
                break;
            }
            utf16_col += (cp > 0xFFFFU) ? 2 : 1;
            pos += consumed;
        }
        return utf16_col;
    } catch (...) {
        return 0;
    }
}

int32_t mithril_utf16_col_to_utf8_byte(const char *line_utf8, int32_t utf16_col) {
    try {
        if (line_utf8 == nullptr || utf16_col <= 0) {
            return 0;
        }
        const size_t total_len = std::strlen(line_utf8);
        const auto *bytes = reinterpret_cast<const unsigned char *>(line_utf8);

        size_t pos = 0;
        int32_t current_u16 = 0;
        while (pos < total_len && current_u16 < utf16_col) {
            uint32_t cp = 0;
            size_t consumed = 0;
            if (!decode_utf8_scalar(bytes, total_len, pos, cp, consumed)) {
                break;
            }
            const int32_t width = (cp > 0xFFFFU) ? 2 : 1;
            if (current_u16 + width > utf16_col) {
                break;
            }
            current_u16 += width;
            pos += consumed;
        }
        return static_cast<int32_t>(pos);
    } catch (...) {
        return 0;
    }
}

} // extern "C"
