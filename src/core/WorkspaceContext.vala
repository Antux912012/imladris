// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;

namespace Imladris.Core {

    /**
     * Per-project immutable/scoped workspace context.
     * Replaces window-global mutable project_dir / session mutations on tab switch.
     */
    public class WorkspaceContext : GLib.Object {
        public string root_dir { get; set; default = ""; }
        public string project_type_id { get; set; default = "standard"; }
        public string session_key { get; set; default = "default"; }
        public bool is_sandboxed { get; set; default = false; }

        public WorkspaceContext (
            string root_dir,
            string project_type_id = "standard",
            string? session_key = null,
            bool is_sandboxed = false
        ) {
            this.root_dir = root_dir;
            this.project_type_id = project_type_id;
            this.session_key = (session_key != null && session_key.length > 0)
                ? session_key
                : (root_dir.length > 0 ? root_dir : "default");
            this.is_sandboxed = is_sandboxed;
        }
    }
}
