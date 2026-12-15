// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#define _GNU_SOURCE
#include "pty_native.h"

#include <errno.h>
#include <fcntl.h>
#include <glib.h>
#include <pty.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static void
on_pty_child_watch (GPid     pid,
                    gint     status,
                    gpointer user_data)
{
    (void) status;
    (void) user_data;
    g_spawn_close_pid (pid);
}

static char **
build_pty_child_env (void)
{
    size_t count = 0;
    if (environ != NULL) {
        for (char **e = environ; *e != NULL; e++) {
            if (strncmp (*e, "TERM=", 5) == 0 || strncmp (*e, "COLORTERM=", 10) == 0) {
                continue;
            }
            count++;
        }
    }

    char **envp = malloc ((count + 3) * sizeof (char *));
    if (envp == NULL) {
        return NULL;
    }

    size_t idx = 0;
    if (environ != NULL) {
        for (char **e = environ; *e != NULL; e++) {
            if (strncmp (*e, "TERM=", 5) == 0 || strncmp (*e, "COLORTERM=", 10) == 0) {
                continue;
            }
            envp[idx++] = *e;
        }
    }
    envp[idx++] = "TERM=xterm-256color";
    envp[idx++] = "COLORTERM=truecolor";
    envp[idx] = NULL;
    return envp;
}

static int
set_fd_flags (int fd)
{
    int fd_flags = fcntl (fd, F_GETFD);
    if (fd_flags < 0) {
        return -1;
    }
    if (fcntl (fd, F_SETFD, fd_flags | FD_CLOEXEC) < 0) {
        return -1;
    }

    int fl_flags = fcntl (fd, F_GETFL);
    if (fl_flags < 0) {
        return -1;
    }
    if (fcntl (fd, F_SETFL, fl_flags | O_NONBLOCK) < 0) {
        return -1;
    }

    return 0;
}

int
imladris_pty_spawn (const char *shell,
                    const char *cwd,
                    int         rows,
                    int         cols,
                    int        *out_master_fd,
                    int        *out_child_pid)
{
    if (out_master_fd == NULL || out_child_pid == NULL) {
        errno = EINVAL;
        return -1;
    }

    *out_master_fd = -1;
    *out_child_pid = -1;

    int safe_rows = (rows > 0 && rows <= 65535) ? rows : 24;
    int safe_cols = (cols > 0 && cols <= 65535) ? cols : 80;

    struct winsize ws;
    memset (&ws, 0, sizeof (ws));
    ws.ws_row = (unsigned short) safe_rows;
    ws.ws_col = (unsigned short) safe_cols;

    const char *chosen_shell = shell;
    if (chosen_shell == NULL || chosen_shell[0] == '\0') {
        chosen_shell = getenv ("SHELL");
    }
    if (chosen_shell == NULL || chosen_shell[0] == '\0') {
        chosen_shell = "/bin/sh";
    }

    char **child_env = build_pty_child_env ();
    if (child_env == NULL) {
        errno = ENOMEM;
        return -1;
    }

    int master_fd = -1;
    pid_t pid = forkpty (&master_fd, NULL, NULL, &ws);
    if (pid < 0) {
        int saved_errno = errno;
        free (child_env);
        errno = saved_errno;
        return -1;
    }

    if (pid == 0) {
        if (cwd != NULL && cwd[0] != '\0') {
            if (chdir (cwd) != 0) {
                /* Keep inherited cwd if target directory is unavailable. */
            }
        }

        char *const shell_argv[] = { (char *) chosen_shell, "-l", NULL };
        execve (chosen_shell, shell_argv, child_env);
        if (strcmp (chosen_shell, "/bin/sh") != 0) {
            char *const fallback_argv[] = { "/bin/sh", "-l", NULL };
            execve ("/bin/sh", fallback_argv, child_env);
        }
        _exit (127);
    }

    free (child_env);

    if (set_fd_flags (master_fd) != 0) {
        int saved_errno = errno;
        close (master_fd);
        imladris_pty_send_signal ((int) pid, SIGHUP);
        if (waitpid (pid, NULL, WNOHANG) == 0) {
            g_child_watch_add ((GPid) pid, on_pty_child_watch, NULL);
        }
        errno = saved_errno;
        return -1;
    }

    *out_master_fd = master_fd;
    *out_child_pid = (int) pid;
    return 0;
}

int
imladris_pty_resize (int master_fd,
                     int rows,
                     int cols)
{
    if (master_fd < 0 || rows <= 0 || cols <= 0 || rows > 65535 || cols > 65535) {
        errno = EINVAL;
        return -1;
    }

    struct winsize ws;
    memset (&ws, 0, sizeof (ws));
    ws.ws_row = (unsigned short) rows;
    ws.ws_col = (unsigned short) cols;

    return ioctl (master_fd, TIOCSWINSZ, &ws) == 0 ? 0 : -1;
}

ssize_t
imladris_pty_write (int         master_fd,
                    const char *data,
                    size_t      len)
{
    if (master_fd < 0 || (data == NULL && len > 0)) {
        errno = EINVAL;
        return -1;
    }
    if (len == 0) {
        return 0;
    }

    ssize_t written = -1;
    do {
        written = write (master_fd, data, len);
    } while (written < 0 && errno == EINTR);

    return written;
}

int
imladris_pty_send_signal (int child_pid,
                          int sig)
{
    if (child_pid <= 0 || sig <= 0) {
        errno = EINVAL;
        return -1;
    }

    if (kill ((pid_t) (-child_pid), sig) == 0) {
        return 0;
    }
    return kill ((pid_t) child_pid, sig) == 0 ? 0 : -1;
}

void
imladris_pty_close (int master_fd,
                    int child_pid)
{
    if (master_fd >= 0) {
        close (master_fd);
    }

    if (child_pid > 0) {
        imladris_pty_send_signal (child_pid, SIGHUP);
        int status = 0;
        pid_t reaped = waitpid ((pid_t) child_pid, &status, WNOHANG);
        if (reaped == 0) {
            g_child_watch_add ((GPid) child_pid, on_pty_child_watch, NULL);
        }
    }
}
