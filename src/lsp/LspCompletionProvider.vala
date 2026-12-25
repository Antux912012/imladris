// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using GtkSource;
using Gee;

namespace Imladris.Lsp {

    public class LspCompletionProposal : GLib.Object, GtkSource.CompletionProposal {
        public LspCompletionItem item { get; set; }

        public LspCompletionProposal (LspCompletionItem item) {
            this.item = item;
        }
    }

    public class LspCompletionProvider : GLib.Object, GtkSource.CompletionProvider {
        public string language_id { get; set; default = "python"; }
        public string? document_uri { get; set; default = null; }

        public LspCompletionProvider (string language_id = "python", string? document_uri = null) {
            this.language_id = language_id;
            this.document_uri = document_uri;
        }

        public string? get_title () {
            return "LSP (%s)".printf (language_id);
        }

        public int get_priority (GtkSource.CompletionContext context) {
            return 25;
        }

        public bool is_trigger (Gtk.TextIter iter, unichar ch) {
            return ch == '.' || ch == '$' || ch == ':';
        }

        public bool key_activates (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal,
            uint keyval,
            Gdk.ModifierType state
        ) {
            return keyval == Gdk.Key.Tab || keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter;
        }

        public GenericArray<GtkSource.CompletionProposal>? list_alternates (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal
        ) {
            return null;
        }

        public void refilter (GtkSource.CompletionContext context, GLib.ListModel model) {
            // Keep existing proposals; GtkSourceCompletion filters or re-populates on demand.
        }

        public void display (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal,
            GtkSource.CompletionCell cell
        ) {
            var p = proposal as LspCompletionProposal;
            if (p == null) {
                return;
            }

            switch (cell.get_column ()) {
                case GtkSource.CompletionColumn.ICON:
                    cell.set_icon_name (icon_for_lsp_kind (p.item.kind));
                    break;
                case GtkSource.CompletionColumn.TYPED_TEXT:
                    cell.set_text (p.item.label);
                    break;
                case GtkSource.CompletionColumn.DETAILS:
                    cell.set_text (p.item.detail);
                    break;
                default:
                    cell.set_text ("");
                    break;
            }
        }

        public void activate (
            GtkSource.CompletionContext context,
            GtkSource.CompletionProposal proposal
        ) {
            var p = proposal as LspCompletionProposal;
            if (p == null) {
                return;
            }

            var buffer = context.get_buffer ();
            if (buffer == null) {
                return;
            }

            Gtk.TextIter start_iter;
            Gtk.TextIter end_iter;
            context.get_bounds (out start_iter, out end_iter);

            buffer.begin_user_action ();
            buffer.delete (ref start_iter, ref end_iter);
            buffer.insert (ref start_iter, p.item.insert_text, -1);
            buffer.end_user_action ();
        }

        public async GLib.ListModel populate_async (
            GtkSource.CompletionContext context,
            GLib.Cancellable? cancellable
        ) throws GLib.Error {
            var store = new GLib.ListStore (typeof (LspCompletionProposal));

            if (document_uri == null || document_uri == "") {
                return store;
            }

            var client = LspClient.get_for_language (language_id);
            if (!client.is_running || !client.is_initialized) {
                return store;
            }

            Gtk.TextIter cursor_iter;
            context.get_bounds (null, out cursor_iter);
            int line = cursor_iter.get_line ();
            int character = cursor_iter.get_line_offset ();

            var items = yield client.request_completion_async (
                document_uri,
                line,
                character,
                cancellable
            );

            foreach (var item in items) {
                store.append (new LspCompletionProposal (item));
            }

            return store;
        }

        private static string icon_for_lsp_kind (int kind) {
            switch (kind) {
                case 2: // Method
                case 3: // Function
                case 4: // Constructor
                    return "lang-function-symbolic";
                case 5: // Field
                case 6: // Variable
                case 10: // Property
                    return "lang-variable-symbolic";
                case 7: // Class
                case 8: // Interface
                case 22: // Struct
                    return "lang-class-symbolic";
                case 9: // Module
                    return "lang-namespace-symbolic";
                case 14: // Keyword
                    return "format-text-bold-symbolic";
                default:
                    return "accessories-text-editor-symbolic";
            }
        }
    }
}
