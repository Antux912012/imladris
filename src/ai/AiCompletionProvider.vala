// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using GtkSource;
using Imladris.Core;

namespace Imladris.AI {

    public class AiCompletionProposal : GLib.Object, GtkSource.CompletionProposal {
        public string text { get; set; }
        public string label { get; set; }
        public string summary { get; set; }

        public AiCompletionProposal (string text, string label, string summary = "") {
            this.text = text;
            this.label = label;
            this.summary = summary;
        }
    }

    public class AiCompletionProvider : GLib.Object, GtkSource.CompletionProvider {

        private AiClient? shared_client = null;

        public AiCompletionProvider () {
        }

        public string? get_title () {
            return "Elrond AI";
        }

        public int get_priority (GtkSource.CompletionContext context) {
            return 5; // Lower priority than instant IntelliSense (30), snippets (20), and document words (10)
        }

        public bool is_trigger (Gtk.TextIter iter, unichar ch) {
            // Never hijack per-keystroke interactive triggers; participate when completion starts or on Ctrl+Space
            return false;
        }

        public bool key_activates (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal, uint keyval, Gdk.ModifierType state) {
            return keyval == Gdk.Key.Tab || keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter;
        }

        public GenericArray<GtkSource.CompletionProposal>? list_alternates (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal) {
            return null;
        }

        public void activate (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal) {
            var p = proposal as AiCompletionProposal;
            if (p != null) {
                Gtk.TextIter cursor_iter;
                context.get_bounds (null, out cursor_iter);
                var buffer = context.get_buffer ();
                if (buffer == null) {
                    return;
                }
                buffer.begin_user_action ();
                buffer.insert (ref cursor_iter, p.text, -1);
                buffer.end_user_action ();
            }
        }

        public void display (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal, GtkSource.CompletionCell cell) {
            var p = proposal as AiCompletionProposal;
            if (p == null) return;

            switch (cell.get_column ()) {
                case GtkSource.CompletionColumn.ICON:
                    cell.set_icon_name ("system-run-symbolic");
                    break;
                case GtkSource.CompletionColumn.TYPED_TEXT:
                    cell.set_text (p.label);
                    break;
                case GtkSource.CompletionColumn.DETAILS:
                    cell.set_text (p.summary.length > 0 ? p.summary : "Elrond AI");
                    break;
                default:
                    break;
            }
        }

        public async GLib.ListModel populate_async (GtkSource.CompletionContext context, GLib.Cancellable? cancellable) throws GLib.Error {
            var store = new GLib.ListStore (typeof (AiCompletionProposal));
            var settings = SettingsManager.get_default ();

            if (!settings.inline_completion_enabled) {
                return store;
            }

            var elrond = ElrondEngineController.get_default ();
            var config_mgr = AiConfigManager.get_default ();
            bool elrond_ready = elrond.is_ready;
            bool cloud_ready = config_mgr.has_valid_key (config_mgr.active_provider);

            if (!elrond_ready && !cloud_ready) {
                return store;
            }

            var buffer = context.get_buffer ();
            if (buffer == null) {
                return store;
            }

            Gtk.TextIter cursor_iter;
            context.get_bounds (null, out cursor_iter);

            // Inspect line before cursor
            Gtk.TextIter line_start = cursor_iter;
            line_start.set_line_offset (0);
            string line_prefix = buffer.get_text (line_start, cursor_iter, false);
            bool manual = (context.get_activation () == GtkSource.CompletionActivation.USER_REQUESTED);
            if (!manual && line_prefix.strip ().length < 4) {
                return store; // Keep short interactive typing instant without waiting on AI
            }

            // Extract window of context before and after cursor
            Gtk.TextIter prefix_start = cursor_iter;
            prefix_start.backward_chars (800);
            string prefix = buffer.get_text (prefix_start, cursor_iter, false);

            Gtk.TextIter suffix_end = cursor_iter;
            suffix_end.forward_chars (200);
            string suffix = buffer.get_text (cursor_iter, suffix_end, false);

            // Debounce 250ms so rapid typing does not flood AI completion requests
            if (cancellable != null && cancellable.is_cancelled ()) {
                return store;
            }
            uint delay_id = 0;
            ulong cancel_hid = 0;
            SourceFunc resume = populate_async.callback;
            bool resumed = false;
            delay_id = GLib.Timeout.add (250, () => {
                delay_id = 0;
                if (!resumed) {
                    resumed = true;
                    resume ();
                }
                return false;
            });
            if (cancellable != null) {
                cancel_hid = cancellable.connect (() => {
                    if (delay_id != 0) {
                        GLib.Source.remove (delay_id);
                        delay_id = 0;
                    }
                    if (!resumed) {
                        resumed = true;
                        GLib.Idle.add (() => {
                            resume ();
                            return false;
                        });
                    }
                });
            }
            yield;
            if (cancel_hid != 0 && cancellable != null) {
                cancellable.disconnect (cancel_hid);
            }
            if (cancellable != null && cancellable.is_cancelled ()) {
                return store;
            }

            string lang_id = "";
            var src_buf = buffer as GtkSource.Buffer;
            if (src_buf != null && src_buf.language != null) {
                lang_id = src_buf.language.id ?? "";
            }

            string completion_code = "";
            try {
                if (elrond_ready) {
                    completion_code = yield elrond.complete_code_async (prefix, suffix, lang_id, cancellable);
                } else if (cloud_ready) {
                    var cfg = Core.AiConfigManager.get_default ();
                    if (cfg.active_provider.is_free_tier () && !cfg.free_api_consent_accepted) {
                        return store;
                    }
                    if (shared_client == null) {
                        shared_client = new AiClient ();
                    }
                    completion_code = yield shared_client.complete_code_async (prefix, suffix, cancellable, lang_id);
                }
            } catch (GLib.IOError.CANCELLED c) {
                return store;
            } catch (GLib.Error e) {
                return store;
            }

            if (completion_code.strip ().length > 0) {
                string first_line = completion_code.strip ().split ("\n")[0];
                if (first_line.length > 50) first_line = first_line.substring (0, 47) + "...";
                string summary = (completion_code.contains ("\n")) ? "Multi-line code" : "Inline completion";
                store.append (new AiCompletionProposal (completion_code, first_line, summary));
            }

            return store;
        }

        public void refilter (GtkSource.CompletionContext context, GLib.ListModel model) {
            // Proposals are generated contextually
        }
    }
}
