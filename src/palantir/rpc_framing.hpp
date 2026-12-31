// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#ifndef IMLADRIS_PALANTIR_RPC_FRAMING_HPP
#define IMLADRIS_PALANTIR_RPC_FRAMING_HPP

#include <glib.h>
#include <unistd.h>

#include <cctype>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace palantir {

inline bool write_all(int fd, const char *buf, size_t len) {
    size_t sent = 0;
    while (sent < len) {
        const ssize_t n = ::write(fd, buf + sent, len - sent);
        if (n > 0) {
            sent += static_cast<size_t>(n);
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            return false;
        }
    }
    return true;
}

inline bool write_framed_json(int fd, const std::string &json) {
    const std::string header = "Content-Length: " + std::to_string(json.size()) + "\r\n\r\n";
    return write_all(fd, header.data(), header.size()) && write_all(fd, json.data(), json.size());
}

inline bool read_exact(int fd, char *buf, size_t len) {
    size_t got = 0;
    while (got < len) {
        const ssize_t n = ::read(fd, buf + got, len - got);
        if (n > 0) {
            got += static_cast<size_t>(n);
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            return false;
        }
    }
    return true;
}

inline bool read_framed_json(int fd, std::string &out_json) {
    out_json.clear();
    std::string header;
    header.reserve(128);
    char ch = '\0';
    while (true) {
        const ssize_t n = ::read(fd, &ch, 1);
        if (n == 0) {
            return false;
        }
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        header.push_back(ch);
        if (header.size() >= 4 &&
            header.compare(header.size() - 4, 4, "\r\n\r\n") == 0) {
            break;
        }
        if (header.size() > 8192) {
            return false;
        }
    }

    size_t content_length = 0;
    size_t pos = 0;
    while (pos < header.size()) {
        size_t eol = header.find("\r\n", pos);
        if (eol == std::string::npos) break;
        std::string line = header.substr(pos, eol - pos);
        pos = eol + 2;
        if (line.empty()) continue;

        std::string lower = line;
        for (char &c : lower) {
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        if (lower.rfind("content-length:", 0) == 0) {
            std::string val = line.substr(15);
            char *endp = nullptr;
            unsigned long long parsed = std::strtoull(val.c_str(), &endp, 10);
            content_length = static_cast<size_t>(parsed);
        }
    }

    if (content_length == 0 || content_length > (64U * 1024U * 1024U)) {
        return false;
    }

    out_json.resize(content_length);
    return read_exact(fd, out_json.data(), content_length);
}

std::string build_bwrap_error_or_prefix(
    const std::string &workspace_dir,
    bool airgapped,
    std::vector<std::string> &argv_prefix_out,
    std::string &error_out
);

} // namespace palantir

#endif
