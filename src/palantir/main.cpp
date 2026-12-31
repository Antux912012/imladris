// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "imladris_mithril.h"
#include "rpc_framing.hpp"

#include <fcntl.h>
#include <glib.h>
#include <json-glib/json-glib.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace palantir {
const char *get_r_worker_driver_script();
const char *get_python_worker_driver_script();
} // namespace palantir

namespace {

std::string hex_encode(const std::string &in) {
    static constexpr char kHex[] = "0123456789abcdef";
    std::string out;
    out.reserve(in.size() * 2);
    for (unsigned char c : in) {
        out.push_back(kHex[(c >> 4) & 0x0FU]);
        out.push_back(kHex[c & 0x0FU]);
    }
    return out;
}

std::string hex_decode(const std::string &hex) {
    auto nib = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    std::string out;
    if (hex.size() % 2 != 0) return out;
    out.reserve(hex.size() / 2);
    for (size_t i = 0; i < hex.size(); i += 2) {
        int hi = nib(hex[i]);
        int lo = nib(hex[i + 1]);
        if (hi < 0 || lo < 0) return "";
        out.push_back(static_cast<char>((hi << 4) | lo));
    }
    return out;
}

std::string read_line_fd(int fd) {
    std::string line;
    char ch = '\0';
    while (true) {
        const ssize_t n = ::read(fd, &ch, 1);
        if (n == 0) break;
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (ch == '\n') break;
        if (ch != '\r') line.push_back(ch);
    }
    return line;
}

std::vector<std::string> split_pipe(const std::string &s, char sep) {
    std::vector<std::string> parts;
    size_t start = 0;
    while (true) {
        size_t pos = s.find(sep, start);
        if (pos == std::string::npos) {
            parts.push_back(s.substr(start));
            break;
        }
        parts.push_back(s.substr(start, pos - start));
        start = pos + 1;
    }
    return parts;
}

std::string json_to_string(JsonBuilder *builder) {
    JsonNode *root = json_builder_get_root(builder);
    JsonGenerator *gen = json_generator_new();
    json_generator_set_pretty(gen, FALSE);
    json_generator_set_root(gen, root);
    gsize len = 0;
    gchar *data = json_generator_to_data(gen, &len);
    std::string out(data ? data : "", len);
    g_free(data);
    g_object_unref(gen);
    json_node_unref(root);
    g_object_unref(builder);
    return out;
}

std::string make_error_response(const std::string &id_json, int code, const std::string &msg) {
    JsonBuilder *b = json_builder_new();
    json_builder_begin_object(b);
    json_builder_set_member_name(b, "jsonrpc");
    json_builder_add_string_value(b, "2.0");
    json_builder_set_member_name(b, "id");
    if (id_json.empty() || id_json == "null") {
        json_builder_add_null_value(b);
    } else {
        json_builder_add_int_value(b, std::strtoll(id_json.c_str(), nullptr, 10));
    }
    json_builder_set_member_name(b, "error");
    json_builder_begin_object(b);
    json_builder_set_member_name(b, "code");
    json_builder_add_int_value(b, code);
    json_builder_set_member_name(b, "message");
    json_builder_add_string_value(b, msg.c_str());
    json_builder_end_object(b);
    json_builder_end_object(b);
    return json_to_string(b);
}

std::string make_notification(const char *method, JsonBuilder *params_builder) {
    JsonNode *params_node = json_builder_get_root(params_builder);
    g_object_unref(params_builder);

    JsonBuilder *b = json_builder_new();
    json_builder_begin_object(b);
    json_builder_set_member_name(b, "jsonrpc");
    json_builder_add_string_value(b, "2.0");
    json_builder_set_member_name(b, "method");
    json_builder_add_string_value(b, method);
    json_builder_set_member_name(b, "params");
    json_builder_add_value(b, params_node);
    json_builder_end_object(b);
    return json_to_string(b);
}

struct CachedChunk {
    std::string stdout_text;
    std::string stderr_text;
    std::string plot_b64;
};

struct WorkerSession {
    std::string session_id;
    std::string language;
    std::string workspace_dir;
    std::string env_path;
    bool airgapped = false;
    std::string runtime_version;
    pid_t pid = -1;
    int ctl_to_worker = -1;
    int ctl_from_worker = -1;
    std::map<std::string, CachedChunk> cache;
    std::mutex cache_mu;
    std::thread exec_thread;
};

std::mutex g_stdout_mu;
std::mutex g_sessions_mu;
std::map<std::string, std::shared_ptr<WorkerSession>> g_sessions;
int g_next_session_num = 1;

void send_frame(int write_fd, const std::string &payload) {
    std::lock_guard<std::mutex> lock(g_stdout_mu);
    (void)palantir::write_framed_json(write_fd, payload);
}

void join_exec_thread(WorkerSession &s) {
    if (s.exec_thread.joinable()) {
        s.exec_thread.join();
    }
}

void stop_worker(WorkerSession &s) {
    if (s.pid > 0) {
        ::kill(-s.pid, SIGINT);
    }
    if (s.ctl_to_worker >= 0) {
        const char *quit_cmd = "QUIT\n";
        (void)palantir::write_all(s.ctl_to_worker, quit_cmd, std::strlen(quit_cmd));
        ::close(s.ctl_to_worker);
        s.ctl_to_worker = -1;
    }
    if (s.ctl_from_worker >= 0) {
        ::close(s.ctl_from_worker);
        s.ctl_from_worker = -1;
    }
    join_exec_thread(s);
    if (s.pid > 0) {
        int status = 0;
        bool reaped = false;
        for (int i = 0; i < 20; ++i) {
            pid_t r = ::waitpid(s.pid, &status, WNOHANG);
            if (r == s.pid || r < 0) {
                reaped = true;
                break;
            }
            g_usleep(25000);
        }
        if (!reaped) {
            ::kill(-s.pid, SIGTERM);
            for (int i = 0; i < 10; ++i) {
                pid_t r = ::waitpid(s.pid, &status, WNOHANG);
                if (r == s.pid || r < 0) {
                    reaped = true;
                    break;
                }
                g_usleep(25000);
            }
        }
        if (!reaped) {
            ::kill(-s.pid, SIGKILL);
            ::waitpid(s.pid, &status, 0);
        }
        s.pid = -1;
    }
}

bool spawn_worker(WorkerSession &s, std::string &err_out, int &err_code) {
    err_code = -32002;
    std::vector<std::string> bwrap_prefix;
    std::string bwrap_err;
    const std::string mode = palantir::build_bwrap_error_or_prefix(
        s.workspace_dir, s.airgapped, bwrap_prefix, bwrap_err
    );
    if (mode == "error") {
        err_code = -32004;
        err_out = bwrap_err;
        return false;
    }

    std::string runtime_bin;
    std::vector<std::string> cmd_args;
    if (s.language == "r") {
        if (!s.env_path.empty() && g_file_test(s.env_path.c_str(), G_FILE_TEST_IS_EXECUTABLE)) {
            runtime_bin = s.env_path;
        } else {
            gchar *found = g_find_program_in_path("Rscript");
            if (!found) {
                err_out = "Rscript executable not found in PATH.";
                return false;
            }
            runtime_bin = found;
            g_free(found);
        }
        cmd_args = {runtime_bin, "--vanilla", "-e", palantir::get_r_worker_driver_script()};
    } else if (s.language == "python") {
        if (!s.env_path.empty() && g_file_test(s.env_path.c_str(), G_FILE_TEST_IS_EXECUTABLE)) {
            runtime_bin = s.env_path;
        } else {
            gchar *found = g_find_program_in_path("python3");
            if (!found) {
                err_out = "python3 executable not found in PATH.";
                return false;
            }
            runtime_bin = found;
            g_free(found);
        }
        cmd_args = {runtime_bin, "-u", "-c", palantir::get_python_worker_driver_script()};
    } else {
        err_out = "Unsupported worker language: " + s.language;
        return false;
    }

    int in_pipe[2] = {-1, -1};
    int out_pipe[2] = {-1, -1};
    if (::pipe2(in_pipe, O_CLOEXEC) != 0 || ::pipe2(out_pipe, O_CLOEXEC) != 0) {
        if (in_pipe[0] >= 0) ::close(in_pipe[0]);
        if (in_pipe[1] >= 0) ::close(in_pipe[1]);
        if (out_pipe[0] >= 0) ::close(out_pipe[0]);
        if (out_pipe[1] >= 0) ::close(out_pipe[1]);
        err_out = "Failed to create worker control pipes.";
        return false;
    }

    pid_t pid = ::fork();
    if (pid < 0) {
        ::close(in_pipe[0]); ::close(in_pipe[1]);
        ::close(out_pipe[0]); ::close(out_pipe[1]);
        err_out = "fork() failed for worker.";
        return false;
    }

    if (pid == 0) {
        std::signal(SIGPIPE, SIG_DFL);
        ::setpgid(0, 0);
        if (!s.workspace_dir.empty()) {
            (void)::chdir(s.workspace_dir.c_str());
        }
        int safe_in = ::fcntl(in_pipe[0], F_DUPFD_CLOEXEC, 10);
        int safe_out = ::fcntl(out_pipe[1], F_DUPFD_CLOEXEC, 10);
        ::close(in_pipe[0]);
        ::close(in_pipe[1]);
        ::close(out_pipe[0]);
        ::close(out_pipe[1]);
        if (safe_in < 0 || safe_out < 0) {
            ::_exit(126);
        }
        ::dup2(safe_in, 3);
        ::dup2(safe_out, 4);
        ::close(safe_in);
        ::close(safe_out);

        int devnull = ::open("/dev/null", O_RDWR);
        if (devnull >= 0) {
            ::dup2(devnull, 0);
            ::dup2(devnull, 1);
            ::dup2(devnull, 2);
            if (devnull > 4) ::close(devnull);
        }

        std::vector<char *> argv_c;
        for (const auto &a : bwrap_prefix) {
            argv_c.push_back(const_cast<char *>(a.c_str()));
        }
        for (const auto &a : cmd_args) {
            argv_c.push_back(const_cast<char *>(a.c_str()));
        }
        argv_c.push_back(nullptr);
        ::execvp(argv_c[0], argv_c.data());
        ::_exit(127);
    }

    ::close(in_pipe[0]);
    ::close(out_pipe[1]);
    s.pid = pid;
    s.ctl_to_worker = in_pipe[1];
    s.ctl_from_worker = out_pipe[0];

    const std::string ready = read_line_fd(s.ctl_from_worker);
    if (ready.rfind("READY|", 0) != 0) {
        stop_worker(s);
        err_out = "Worker failed to send READY handshake.";
        return false;
    }
    s.runtime_version = ready.substr(6);
    return true;
}

void handle_request(int write_fd, const std::string &req_json) {
    JsonParser *parser = json_parser_new();
    GError *gerr = nullptr;
    if (!json_parser_load_from_data(parser, req_json.c_str(), static_cast<gssize>(req_json.size()), &gerr)) {
        if (gerr) g_error_free(gerr);
        g_object_unref(parser);
        palantir::write_framed_json(write_fd, make_error_response("null", -32700, "Parse error"));
        return;
    }

    JsonNode *root = json_parser_get_root(parser);
    if (!root || !JSON_NODE_HOLDS_OBJECT(root)) {
        g_object_unref(parser);
        palantir::write_framed_json(write_fd, make_error_response("null", -32600, "Invalid request"));
        return;
    }
    JsonObject *req = json_node_get_object(root);

    std::string id_str = "null";
    int64_t id_val = 0;
    if (json_object_has_member(req, "id")) {
        JsonNode *id_node = json_object_get_member(req, "id");
        if (JSON_NODE_HOLDS_VALUE(id_node)) {
            id_val = json_node_get_int(id_node);
            id_str = std::to_string(id_val);
        }
    }

    const char *method_c = json_object_has_member(req, "method")
        ? json_object_get_string_member(req, "method")
        : "";
    const std::string method = method_c ? method_c : "";
    JsonObject *params = (json_object_has_member(req, "params") &&
                          JSON_NODE_HOLDS_OBJECT(json_object_get_member(req, "params")))
        ? json_object_get_object_member(req, "params")
        : nullptr;

    auto send_result = [&](JsonBuilder *result_builder) {
        JsonNode *res_node = json_builder_get_root(result_builder);
        g_object_unref(result_builder);
        JsonBuilder *b = json_builder_new();
        json_builder_begin_object(b);
        json_builder_set_member_name(b, "jsonrpc");
        json_builder_add_string_value(b, "2.0");
        json_builder_set_member_name(b, "id");
        json_builder_add_int_value(b, id_val);
        json_builder_set_member_name(b, "result");
        json_builder_add_value(b, res_node);
        json_builder_end_object(b);
        send_frame(write_fd, json_to_string(b));
    };

    if (method == "session.start" && params != nullptr) {
        auto s = std::make_shared<WorkerSession>();
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            s->session_id = "s-" + std::to_string(g_next_session_num++);
        }
        s->language = json_object_has_member(params, "language") ? json_object_get_string_member(params, "language") : "";
        s->workspace_dir = json_object_has_member(params, "workspace_dir") ? json_object_get_string_member(params, "workspace_dir") : ".";
        s->env_path = (json_object_has_member(params, "env_path") && !json_object_get_null_member(params, "env_path"))
            ? json_object_get_string_member(params, "env_path") : "";
        s->airgapped = json_object_has_member(params, "airgapped") ? json_object_get_boolean_member(params, "airgapped") : false;

        std::string err;
        int err_code = -32002;
        if (!spawn_worker(*s, err, err_code)) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, err_code, err));
            return;
        }
        std::string sid = s->session_id;
        std::string rver = s->runtime_version;
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            g_sessions.emplace(sid, s);
        }

        JsonBuilder *rb = json_builder_new();
        json_builder_begin_object(rb);
        json_builder_set_member_name(rb, "session_id");
        json_builder_add_string_value(rb, sid.c_str());
        json_builder_set_member_name(rb, "runtime_version");
        json_builder_add_string_value(rb, rver.c_str());
        json_builder_end_object(rb);
        send_result(rb);
    } else if (method == "session.restart" && params != nullptr) {
        const std::string sid = json_object_has_member(params, "session_id") ? json_object_get_string_member(params, "session_id") : "";
        std::shared_ptr<WorkerSession> s;
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            auto it = g_sessions.find(sid);
            if (it != g_sessions.end()) s = it->second;
        }
        if (!s) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, -32003, "Session not found."));
            return;
        }
        stop_worker(*s);
        {
            std::lock_guard<std::mutex> clock(s->cache_mu);
            s->cache.clear();
        }
        std::string err;
        int err_code = -32002;
        if (!spawn_worker(*s, err, err_code)) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, err_code, err));
            return;
        }
        JsonBuilder *rb = json_builder_new();
        json_builder_begin_object(rb);
        json_builder_set_member_name(rb, "session_id");
        json_builder_add_string_value(rb, sid.c_str());
        json_builder_set_member_name(rb, "restarted");
        json_builder_add_boolean_value(rb, TRUE);
        json_builder_end_object(rb);
        send_result(rb);
    } else if (method == "chunk.interrupt" && params != nullptr) {
        const std::string sid = json_object_has_member(params, "session_id") ? json_object_get_string_member(params, "session_id") : "";
        std::shared_ptr<WorkerSession> s;
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            auto it = g_sessions.find(sid);
            if (it != g_sessions.end()) s = it->second;
        }
        if (!s || s->pid <= 0) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, -32003, "Session not found."));
            return;
        }
        ::kill(-s->pid, SIGINT);
        JsonBuilder *rb = json_builder_new();
        json_builder_begin_object(rb);
        json_builder_set_member_name(rb, "interrupted");
        json_builder_add_boolean_value(rb, TRUE);
        json_builder_end_object(rb);
        send_result(rb);
    } else if (method == "chunk.execute" && params != nullptr) {
        const std::string sid = json_object_has_member(params, "session_id") ? json_object_get_string_member(params, "session_id") : "";
        const std::string chunk_id = json_object_has_member(params, "chunk_id") ? json_object_get_string_member(params, "chunk_id") : "chunk-0";
        const std::string code = json_object_has_member(params, "code") ? json_object_get_string_member(params, "code") : "";
        const std::string cache_key = (json_object_has_member(params, "cache_key") && !json_object_get_null_member(params, "cache_key"))
            ? json_object_get_string_member(params, "cache_key") : "";
        const bool scratchpad = json_object_has_member(params, "scratchpad") ? json_object_get_boolean_member(params, "scratchpad") : false;

        std::shared_ptr<WorkerSession> s;
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            auto it = g_sessions.find(sid);
            if (it != g_sessions.end()) s = it->second;
        }
        if (!s) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, -32003, "Session not found."));
            return;
        }

        // Wait for any previous in-flight execution on this same session.
        join_exec_thread(*s);

        if (!scratchpad && !cache_key.empty()) {
            bool found = false;
            CachedChunk hit;
            {
                std::lock_guard<std::mutex> clock(s->cache_mu);
                auto cit = s->cache.find(cache_key);
                if (cit != s->cache.end()) {
                    found = true;
                    hit = cit->second;
                }
            }
            if (found) {
                if (!hit.stdout_text.empty()) {
                    JsonBuilder *nb = json_builder_new();
                    json_builder_begin_object(nb);
                    json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                    json_builder_set_member_name(nb, "text"); json_builder_add_string_value(nb, hit.stdout_text.c_str());
                    json_builder_end_object(nb);
                    send_frame(write_fd, make_notification("stream.stdout", nb));
                }
                if (!hit.stderr_text.empty()) {
                    JsonBuilder *nb = json_builder_new();
                    json_builder_begin_object(nb);
                    json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                    json_builder_set_member_name(nb, "text"); json_builder_add_string_value(nb, hit.stderr_text.c_str());
                    json_builder_end_object(nb);
                    send_frame(write_fd, make_notification("stream.stderr", nb));
                }
                if (!hit.plot_b64.empty()) {
                    JsonBuilder *nb = json_builder_new();
                    json_builder_begin_object(nb);
                    json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                    json_builder_set_member_name(nb, "mime"); json_builder_add_string_value(nb, "image/svg+xml");
                    json_builder_set_member_name(nb, "path"); json_builder_add_null_value(nb);
                    json_builder_set_member_name(nb, "data_b64"); json_builder_add_string_value(nb, hit.plot_b64.c_str());
                    json_builder_end_object(nb);
                    send_frame(write_fd, make_notification("display.artifact", nb));
                }
                JsonBuilder *done = json_builder_new();
                json_builder_begin_object(done);
                json_builder_set_member_name(done, "chunk_id"); json_builder_add_string_value(done, chunk_id.c_str());
                json_builder_set_member_name(done, "status"); json_builder_add_string_value(done, "ok");
                json_builder_set_member_name(done, "duration_ms"); json_builder_add_int_value(done, 0);
                json_builder_set_member_name(done, "cached"); json_builder_add_boolean_value(done, TRUE);
                json_builder_end_object(done);
                send_frame(write_fd, make_notification("chunk.done", done));

                JsonBuilder *rb = json_builder_new();
                json_builder_begin_object(rb);
                json_builder_set_member_name(rb, "chunk_id"); json_builder_add_string_value(rb, chunk_id.c_str());
                json_builder_set_member_name(rb, "status"); json_builder_add_string_value(rb, "ok");
                json_builder_set_member_name(rb, "cached"); json_builder_add_boolean_value(rb, TRUE);
                json_builder_end_object(rb);
                send_result(rb);
                g_object_unref(parser);
                return;
            }
        }

        // Run worker EXEC off the main RPC reader thread so chunk.interrupt can arrive immediately.
        const int64_t req_id = id_val;
        s->exec_thread = std::thread([s, write_fd, req_id, chunk_id, code, cache_key, scratchpad]() {
            auto t0 = std::chrono::steady_clock::now();
            const std::string cmd_line = "EXEC|" + hex_encode(chunk_id) + "|" + hex_encode(code) + "\n";
            (void)palantir::write_all(s->ctl_to_worker, cmd_line.data(), cmd_line.size());
            const std::string reply = read_line_fd(s->ctl_from_worker);
            auto t1 = std::chrono::steady_clock::now();
            const int64_t ms = std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();

            auto parts = split_pipe(reply, '|');
            std::string status = "error";
            std::string out_text;
            std::string err_text;
            std::string plot_b64;
            if (parts.size() >= 6 && parts[0] == "DONE") {
                status = parts[2];
                out_text = hex_decode(parts[3]);
                err_text = hex_decode(parts[4]);
                const std::string plot_bytes = hex_decode(parts[5]);
                if (!plot_bytes.empty()) {
                    gchar *enc = g_base64_encode(reinterpret_cast<const guchar *>(plot_bytes.data()), plot_bytes.size());
                    if (enc) {
                        plot_b64 = enc;
                        g_free(enc);
                    }
                }
            } else {
                err_text = "Worker protocol error or unexpected exit.";
            }

            if (!out_text.empty()) {
                JsonBuilder *nb = json_builder_new();
                json_builder_begin_object(nb);
                json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                json_builder_set_member_name(nb, "text"); json_builder_add_string_value(nb, out_text.c_str());
                json_builder_end_object(nb);
                send_frame(write_fd, make_notification("stream.stdout", nb));
            }
            if (!err_text.empty()) {
                JsonBuilder *nb = json_builder_new();
                json_builder_begin_object(nb);
                json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                json_builder_set_member_name(nb, "text"); json_builder_add_string_value(nb, err_text.c_str());
                json_builder_end_object(nb);
                send_frame(write_fd, make_notification("stream.stderr", nb));
            }
            if (!plot_b64.empty()) {
                JsonBuilder *nb = json_builder_new();
                json_builder_begin_object(nb);
                json_builder_set_member_name(nb, "chunk_id"); json_builder_add_string_value(nb, chunk_id.c_str());
                json_builder_set_member_name(nb, "mime"); json_builder_add_string_value(nb, "image/svg+xml");
                json_builder_set_member_name(nb, "path"); json_builder_add_null_value(nb);
                json_builder_set_member_name(nb, "data_b64"); json_builder_add_string_value(nb, plot_b64.c_str());
                json_builder_end_object(nb);
                send_frame(write_fd, make_notification("display.artifact", nb));
            }

            if (!scratchpad && !cache_key.empty() && status == "ok") {
                std::lock_guard<std::mutex> clock(s->cache_mu);
                s->cache[cache_key] = CachedChunk{out_text, err_text, plot_b64};
            }

            JsonBuilder *done = json_builder_new();
            json_builder_begin_object(done);
            json_builder_set_member_name(done, "chunk_id"); json_builder_add_string_value(done, chunk_id.c_str());
            json_builder_set_member_name(done, "status"); json_builder_add_string_value(done, status.c_str());
            json_builder_set_member_name(done, "duration_ms"); json_builder_add_int_value(done, ms);
            json_builder_set_member_name(done, "cached"); json_builder_add_boolean_value(done, FALSE);
            json_builder_end_object(done);
            send_frame(write_fd, make_notification("chunk.done", done));

            JsonBuilder *rb = json_builder_new();
            json_builder_begin_object(rb);
            json_builder_set_member_name(rb, "chunk_id"); json_builder_add_string_value(rb, chunk_id.c_str());
            json_builder_set_member_name(rb, "status"); json_builder_add_string_value(rb, status.c_str());
            json_builder_set_member_name(rb, "duration_ms"); json_builder_add_int_value(rb, ms);
            json_builder_set_member_name(rb, "cached"); json_builder_add_boolean_value(rb, FALSE);
            json_builder_end_object(rb);

            JsonNode *res_node = json_builder_get_root(rb);
            g_object_unref(rb);
            JsonBuilder *resp = json_builder_new();
            json_builder_begin_object(resp);
            json_builder_set_member_name(resp, "jsonrpc"); json_builder_add_string_value(resp, "2.0");
            json_builder_set_member_name(resp, "id"); json_builder_add_int_value(resp, req_id);
            json_builder_set_member_name(resp, "result"); json_builder_add_value(resp, res_node);
            json_builder_end_object(resp);
            send_frame(write_fd, json_to_string(resp));
        });
    } else if (method == "env.inspect" && params != nullptr) {
        const std::string sid = json_object_has_member(params, "session_id") ? json_object_get_string_member(params, "session_id") : "";
        std::shared_ptr<WorkerSession> s;
        {
            std::lock_guard<std::mutex> lock(g_sessions_mu);
            auto it = g_sessions.find(sid);
            if (it != g_sessions.end()) s = it->second;
        }
        if (!s) {
            g_object_unref(parser);
            send_frame(write_fd, make_error_response(id_str, -32003, "Session not found."));
            return;
        }
        join_exec_thread(*s);
        const std::string cmd_line = "INSPECT\n";
        (void)palantir::write_all(s->ctl_to_worker, cmd_line.data(), cmd_line.size());
        const std::string reply = read_line_fd(s->ctl_from_worker);
        std::string decoded;
        if (reply.rfind("INSPECT|", 0) == 0) {
            decoded = hex_decode(reply.substr(8));
        }

        JsonBuilder *rb = json_builder_new();
        json_builder_begin_object(rb);
        json_builder_set_member_name(rb, "variables");
        json_builder_begin_array(rb);
        std::istringstream iss(decoded);
        std::string row;
        while (std::getline(iss, row)) {
            if (row.empty()) continue;
            auto cols = split_pipe(row, '\t');
            if (cols.size() < 6) continue;
            json_builder_begin_object(rb);
            json_builder_set_member_name(rb, "name"); json_builder_add_string_value(rb, cols[0].c_str());
            json_builder_set_member_name(rb, "type"); json_builder_add_string_value(rb, cols[1].c_str());
            json_builder_set_member_name(rb, "dims"); json_builder_add_string_value(rb, cols[2].c_str());
            json_builder_set_member_name(rb, "memory_size"); json_builder_add_string_value(rb, cols[3].c_str());
            json_builder_set_member_name(rb, "is_dataframe"); json_builder_add_boolean_value(rb, cols[4] == "1");
            json_builder_set_member_name(rb, "preview"); json_builder_add_string_value(rb, "");
            json_builder_set_member_name(rb, "engine"); json_builder_add_string_value(rb, s->language.c_str());
            json_builder_set_member_name(rb, "columns_csv"); json_builder_add_string_value(rb, cols[5].c_str());
            json_builder_end_object(rb);
        }
        json_builder_end_array(rb);
        json_builder_end_object(rb);
        send_result(rb);
    } else {
        send_frame(write_fd, make_error_response(id_str, -32601, "Method not found: " + method));
    }

    g_object_unref(parser);
}

} // namespace

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    std::signal(SIGPIPE, SIG_IGN);

    std::string req_json;
    while (palantir::read_framed_json(STDIN_FILENO, req_json)) {
        handle_request(STDOUT_FILENO, req_json);
    }

    for (auto &kv : g_sessions) {
        stop_worker(*kv.second);
    }
    g_sessions.clear();
    return 0;
}
