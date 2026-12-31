// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include <glib.h>

#include <string>
#include <vector>

namespace palantir {

bool probe_bwrap_unshare_net(std::string &error_out) {
    gchar *bwrap_path = g_find_program_in_path("bwrap");
    if (bwrap_path == nullptr) {
        error_out = "bwrap is not installed in PATH.";
        return false;
    }

    gchar *argv[] = {
        bwrap_path,
        const_cast<gchar *>("--unshare-net"),
        const_cast<gchar *>("--ro-bind"),
        const_cast<gchar *>("/"),
        const_cast<gchar *>("/"),
        const_cast<gchar *>("--dev"),
        const_cast<gchar *>("/dev"),
        const_cast<gchar *>("--proc"),
        const_cast<gchar *>("/proc"),
        const_cast<gchar *>("--tmpfs"),
        const_cast<gchar *>("/tmp"),
        const_cast<gchar *>("--"),
        const_cast<gchar *>("/usr/bin/true"),
        nullptr
    };

    gint exit_status = 0;
    GError *err = nullptr;
    gchar *stderr_buf = nullptr;
    const gboolean spawned = g_spawn_sync(
        nullptr,
        argv,
        nullptr,
        G_SPAWN_DEFAULT,
        nullptr,
        nullptr,
        nullptr,
        &stderr_buf,
        &exit_status,
        &err
    );
    g_free(bwrap_path);

    if (!spawned) {
        error_out = err && err->message ? err->message : "Failed to execute bwrap.";
        if (err) g_error_free(err);
        g_free(stderr_buf);
        return false;
    }

    const bool ok = g_spawn_check_wait_status(exit_status, &err) == TRUE;
    if (!ok) {
        error_out = (stderr_buf && stderr_buf[0] != '\0')
            ? std::string(stderr_buf)
            : (err && err->message ? err->message : "bwrap --unshare-net failed.");
        if (err) g_error_free(err);
    }
    g_free(stderr_buf);
    return ok;
}

std::string build_bwrap_error_or_prefix(
    const std::string &workspace_dir,
    bool airgapped,
    std::vector<std::string> &argv_prefix_out,
    std::string &error_out
) {
    argv_prefix_out.clear();
    error_out.clear();

    if (!airgapped) {
        return "";
    }

    std::string probe_err;
    if (!probe_bwrap_unshare_net(probe_err)) {
        const bool in_flatpak = g_file_test("/.flatpak-info", G_FILE_TEST_EXISTS);
        const char *allow_fb = g_getenv("IMLADRIS_ALLOW_BWRAP_FALLBACK");
        if (in_flatpak || (allow_fb != nullptr && std::string(allow_fb) == "1")) {
            g_warning("Palantir air-gap bwrap unavailable (%s); continuing under container fallback.", probe_err.c_str());
            return "fallback";
        }
        error_out = std::string("bwrap --unshare-net unavailable for air-gapped worker: ") + probe_err;
        return "error";
    }

    gchar *bwrap_path = g_find_program_in_path("bwrap");
    std::string bin = bwrap_path ? bwrap_path : "/usr/bin/bwrap";
    g_free(bwrap_path);

    argv_prefix_out = {
        bin,
        "--unshare-net",
        "--ro-bind", "/", "/",
        "--bind", workspace_dir, workspace_dir,
        "--dev", "/dev",
        "--proc", "/proc",
        "--tmpfs", "/tmp",
        "--"
    };
    return "bwrap";
}

} // namespace palantir
