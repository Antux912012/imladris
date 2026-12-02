// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#ifndef IMLADRIS_PTY_NATIVE_H
#define IMLADRIS_PTY_NATIVE_H

#include <stddef.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

int imladris_pty_spawn (const char *shell,
                        const char *cwd,
                        int         rows,
                        int         cols,
                        int        *out_master_fd,
                        int        *out_child_pid);

int imladris_pty_resize (int master_fd,
                         int rows,
                         int cols);

ssize_t imladris_pty_write (int         master_fd,
                            const char *data,
                            size_t      len);

int imladris_pty_send_signal (int child_pid,
                              int sig);

void imladris_pty_close (int master_fd,
                         int child_pid);

#ifdef __cplusplus
}
#endif

#endif /* IMLADRIS_PTY_NATIVE_H */
