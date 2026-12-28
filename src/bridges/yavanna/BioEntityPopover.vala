// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Self-contained popover bridge for resolving cloud
 * bioinformatics accessions (UniProtKB & Ensembl) and calculating biophysical
 * properties for RT-qPCR oligos and primers in memory.
 *
 * Architectural Position:
 * Popover inspector attached to the main window header bar or ribbon.
 * Upstream caller: Imladris.Window.
 * Downstream dependencies: libsoup-3.0, json-glib-1.0, GTK4, Libadwaita.
 *
 * Concurrency Constraints:
 * Network queries run asynchronously via Soup.Session on the GLib MainContext thread.
 * In-memory sequence computations execute without blocking the UI frame budget.
 */

using GLib;
using Gtk;
using Adw;
using Soup;
using Json;

namespace Imladris.Bridges.Yavanna {

    public errordomain YavannaError {
        NETWORK_ERROR,
        ENTITY_NOT_FOUND,
        PARSE_ERROR,
        INVALID_SEQUENCE
    }

    public class BioEntityPopover : Gtk.Popover {

        /**
         * Emitted when the user requests injection of a Markdown snippet,
         * citation badge, oligo specification table, or R/Python code chunk.
         */
        public signal void insert_snippet_requested (string qmd_snippet);

        private Soup.Session http_session;
        private GLib.Cancellable? active_cancellable = null;

        // Tab 1: Cloud Bio-Accession Resolver state
        private Gtk.DropDown db_selector;
        private Gtk.SearchEntry accession_entry;
        private Gtk.Button btn_resolve;
        private Gtk.Spinner resolve_spinner;
        private Gtk.Label resolve_status_label;
        private Adw.ActionRow row_title;
        private Adw.ActionRow row_organism;
        private Adw.ActionRow row_spec;
        private Gtk.Box action_bar_box;
        private Gtk.Button btn_inject_md;
        private Gtk.Button btn_inject_r;
        private Gtk.Button btn_inject_py;

        // Resolved entity cache
        private string resolved_db = "";
        private string resolved_id = "";
        private string resolved_name = "";
        private string resolved_spec = "";
        private string resolved_canonical_url = "";
        private string resolved_api_url = "";

        // Tab 2: RT-qPCR Oligo Calculator state
        private Gtk.Entry oligo_entry;
        private Gtk.Label lbl_length_val;
        private Gtk.Label lbl_gc_val;
        private Gtk.Label lbl_tm_val;
        private Gtk.Label lbl_mw_val;
        private Gtk.Label lbl_rev_comp_val;
        private Gtk.Label oligo_validation_label;
        private Gtk.Button btn_inject_oligo;

        // Oligo cached metrics
        private string clean_sequence = "";
        private string reverse_complement = "";
        private int oligo_length = 0;
        private double oligo_gc_percent = 0.0;
        private double oligo_tm = 0.0;
        private double oligo_mw = 0.0;
        private bool oligo_is_rna = false;
        private bool oligo_is_mixed = false;

        private static bool json_has_value (Json.Object obj, string key) {
            return obj.has_member (key) && !obj.get_member (key).is_null ();
        }

        private static Json.Object? json_get_object (Json.Object obj, string key) {
            if (json_has_value (obj, key) && obj.get_member (key).get_node_type () == Json.NodeType.OBJECT) {
                return obj.get_object_member (key);
            }
            return null;
        }

        private static Json.Array? json_get_array (Json.Object obj, string key) {
            if (json_has_value (obj, key) && obj.get_member (key).get_node_type () == Json.NodeType.ARRAY) {
                return obj.get_array_member (key);
            }
            return null;
        }

        private static string json_get_string (Json.Object obj, string key, string fallback = "") {
            if (json_has_value (obj, key)) {
                return obj.get_string_member (key) ?? fallback;
            }
            return fallback;
        }

        private static int64 json_get_int (Json.Object obj, string key, int64 fallback = 0) {
            if (json_has_value (obj, key)) {
                return obj.get_int_member (key);
            }
            return fallback;
        }

        public BioEntityPopover () {
            GLib.Object ();
            this.http_session = new Soup.Session ();
            this.http_session.timeout = 10;
            this.http_session.user_agent = "Imladris-Scientific-Workbench/1.0";

            build_ui ();
        }

        private void build_ui () {
            var main_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_start = 12,
                margin_end = 12,
                margin_top = 10,
                margin_bottom = 10,
                width_request = 440
            };

            // Header Title
            var header_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                margin_bottom = 4
            };
            var title_icon = new Gtk.Image.from_icon_name ("applications-science-symbolic") {
                pixel_size = 18
            };
            var title_label = new Gtk.Label ("<b>Yavanna Bio-Entity &amp; Oligo Inspector</b>") {
                use_markup = true,
                xalign = 0,
                hexpand = true
            };
            header_box.append (title_icon);
            header_box.append (title_label);
            main_box.append (header_box);

            // Notebook / ViewStack for 2 Tabs
            var view_stack = new Adw.ViewStack ();
            view_stack.add_titled (build_tab1_resolver (), "resolver", "Accession Resolver");
            view_stack.add_titled (build_tab2_oligo (), "oligo", "RT-qPCR Oligo");

            var stack_switcher = new Adw.ViewSwitcher () {
                stack = view_stack,
                policy = Adw.ViewSwitcherPolicy.WIDE,
                halign = Gtk.Align.CENTER,
                margin_bottom = 6
            };
            main_box.append (stack_switcher);
            main_box.append (view_stack);

            this.set_child (main_box);
        }

        // =====================================================================
        // TAB 1: CLOUD BIO-ACCESSION RESOLVER
        // =====================================================================
        private Gtk.Widget build_tab1_resolver () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);

            // DB selection row & search
            var db_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var db_model = new Gtk.StringList ({
                "UniProtKB (Protein)",
                "Ensembl (Multi-Species Gene)"
            });
            db_selector = new Gtk.DropDown (db_model, null) {
                selected = 0
            };
            db_selector.notify["selected"].connect (() => {
                if (db_selector.selected == 0) {
                    accession_entry.placeholder_text = "e.g., P04637 or TP53_HUMAN";
                } else {
                    accession_entry.placeholder_text = "e.g., BRCA1, mus_musculus:Tp53, or ENSG00000012048";
                }
            });
            db_box.append (db_selector);

            accession_entry = new Gtk.SearchEntry () {
                placeholder_text = "e.g., P04637 or TP53_HUMAN",
                hexpand = true
            };
            accession_entry.activate.connect (on_resolve_triggered);
            db_box.append (accession_entry);

            btn_resolve = new Gtk.Button.from_icon_name ("system-search-symbolic") {
                tooltip_text = "Resolve Accession Metadata"
            };
            btn_resolve.clicked.connect (on_resolve_triggered);
            db_box.append (btn_resolve);

            box.append (db_box);

            // Status indication
            var status_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                halign = Gtk.Align.START,
                margin_top = 2
            };
            resolve_spinner = new Gtk.Spinner () {
                spinning = false,
                visible = false
            };
            resolve_status_label = new Gtk.Label ("Enter an accession or gene symbol to resolve") {
                css_classes = { "caption", "dim-label" }
            };
            status_box.append (resolve_spinner);
            status_box.append (resolve_status_label);
            box.append (status_box);

            // Resolved Property Rows
            var result_group = new Adw.PreferencesGroup () {
                title = "Resolved Bio-Entity Properties"
            };

            row_title = new Adw.ActionRow () {
                title = "Title / Symbol",
                subtitle = "—"
            };
            row_title.add_css_class ("property");
            result_group.add (row_title);

            row_organism = new Adw.ActionRow () {
                title = "Organism and Taxon",
                subtitle = "—"
            };
            row_organism.add_css_class ("property");
            result_group.add (row_organism);

            row_spec = new Adw.ActionRow () {
                title = "Coordinates / Spec",
                subtitle = "—"
            };
            row_spec.add_css_class ("property");
            result_group.add (row_spec);

            box.append (result_group);

            // Action Injection Bar
            action_bar_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                halign = Gtk.Align.END,
                margin_top = 6
            };

            btn_inject_md = new Gtk.Button.with_label ("+ Markdown Provenance") {
                sensitive = false,
                css_classes = { "pill-button" }
            };
            btn_inject_md.clicked.connect (on_inject_md_clicked);
            action_bar_box.append (btn_inject_md);

            btn_inject_r = new Gtk.Button.with_label ("+ R Chunk") {
                sensitive = false,
                css_classes = { "pill-button" }
            };
            btn_inject_r.clicked.connect (on_inject_r_clicked);
            action_bar_box.append (btn_inject_r);

            btn_inject_py = new Gtk.Button.with_label ("+ Py Chunk") {
                sensitive = false,
                css_classes = { "pill-button" }
            };
            btn_inject_py.clicked.connect (on_inject_py_clicked);
            action_bar_box.append (btn_inject_py);

            box.append (action_bar_box);
            return box;
        }

        private uint64 request_gen = 0;

        private void on_resolve_triggered () {
            string query = accession_entry.text.strip ();
            if (query.length == 0) return;

            if (active_cancellable != null) {
                active_cancellable.cancel ();
            }
            active_cancellable = new GLib.Cancellable ();
            uint64 my_gen = ++request_gen;

            resolve_spinner.visible = true;
            resolve_spinner.spinning = true;
            btn_resolve.sensitive = false;
            resolve_status_label.label = @"Querying $(db_selector.selected == 0 ? "UniProtKB" : "Ensembl")...";

            if (db_selector.selected == 0) {
                resolve_uniprot_async.begin (query, active_cancellable, my_gen);
            } else {
                resolve_ensembl_async.begin (query, active_cancellable, my_gen);
            }
        }

        private async void resolve_uniprot_async (string accession, GLib.Cancellable cancellable, uint64 my_gen) {
            string clean_acc = accession.strip ().up ();
            string url = @"https://rest.uniprot.org/uniprotkb/$(GLib.Uri.escape_string (clean_acc, null, false)).json";
            string? egress_err = null;
            if (!Core.EgressGuard.validate_url (url, "UniProtKB Lookup", out egress_err)) {
                if (my_gen == request_gen) {
                    resolve_status_label.label = @"✖ $(egress_err ?? "Blocked by policy")";
                    clear_resolved_cache ();
                    resolve_spinner.spinning = false;
                    resolve_spinner.visible = false;
                    btn_resolve.sensitive = true;
                }
                return;
            }
            var msg = new Soup.Message ("GET", url);
            msg.request_headers.append ("Accept", "application/json");

            try {
                var bytes = yield http_session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
                if (msg.status_code != 200) {
                    string search_url = @"https://rest.uniprot.org/uniprotkb/search?query=$(GLib.Uri.escape_string (clean_acc, null, false))&size=1";
                    var smsg = new Soup.Message ("GET", search_url);
                    smsg.request_headers.append ("Accept", "application/json");
                    var sbytes = yield http_session.send_and_read_async (smsg, GLib.Priority.DEFAULT, cancellable);
                    if (smsg.status_code == 200 && sbytes != null) {
                        var sp = new Json.Parser ();
                        sp.load_from_data (Core.PlatformUtils.bytes_to_string (sbytes), -1);
                        var sroot = sp.get_root ();
                        if (sroot != null && sroot.get_node_type () == Json.NodeType.OBJECT) {
                            var sobj = sroot.get_object ();
                            var results_arr = json_get_array (sobj, "results");
                            if (results_arr != null && results_arr.get_length () > 0) {
                                var first_node = results_arr.get_element (0);
                                if (first_node.get_node_type () == Json.NodeType.OBJECT) {
                                    var first_hit = first_node.get_object ();
                                    string hit_acc = json_get_string (first_hit, "primaryAccession");
                                    if (hit_acc.length > 0) {
                                        clean_acc = hit_acc;
                                        url = @"https://rest.uniprot.org/uniprotkb/$(GLib.Uri.escape_string (clean_acc, null, false)).json";
                                        msg = new Soup.Message ("GET", url);
                                        msg.request_headers.append ("Accept", "application/json");
                                        bytes = yield http_session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
                                    }
                                }
                            }
                        }
                    }
                }
                if (msg.status_code != 200) {
                    throw new YavannaError.ENTITY_NOT_FOUND (@"UniProt returned HTTP $(msg.status_code)");
                }

                string json_text = Core.PlatformUtils.bytes_to_string (bytes);
                var parser = new Json.Parser ();
                parser.load_from_data (json_text);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    throw new YavannaError.PARSE_ERROR ("Invalid JSON payload from UniProt");
                }
                var obj = root.get_object ();

                string prim_acc = json_get_string (obj, "primaryAccession", accession);

                string full_name = "Protein";
                var pd = json_get_object (obj, "proteinDescription");
                if (pd != null) {
                    var rn = json_get_object (pd, "recommendedName");
                    if (rn != null) {
                        var fn = json_get_object (rn, "fullName");
                        if (fn != null) {
                            full_name = json_get_string (fn, "value", full_name);
                        }
                    } else {
                        var sn_arr = json_get_array (pd, "submissionNames");
                        if (sn_arr != null && sn_arr.get_length () > 0 && sn_arr.get_element (0).get_node_type () == Json.NodeType.OBJECT) {
                            var fn = json_get_object (sn_arr.get_object_element (0), "fullName");
                            if (fn != null) {
                                full_name = json_get_string (fn, "value", full_name);
                            }
                        }
                    }
                }

                string org_name = "Unknown organism";
                int64 taxon_id = 0;
                var org = json_get_object (obj, "organism");
                if (org != null) {
                    org_name = json_get_string (org, "scientificName", org_name);
                    taxon_id = json_get_int (org, "taxonId", 0);
                }

                int64 seq_len = 0;
                int64 mol_wt = 0;
                var seq = json_get_object (obj, "sequence");
                if (seq != null) {
                    seq_len = json_get_int (seq, "length", 0);
                    mol_wt = json_get_int (seq, "molWeight", 0);
                }

                // Cache resolved metadata
                resolved_db = "UniProtKB";
                resolved_id = prim_acc;
                resolved_name = full_name;
                resolved_spec = @"Length: $(seq_len) aa | Mass: $(mol_wt) Da";
                resolved_canonical_url = @"https://www.uniprot.org/uniprotkb/$(GLib.Uri.escape_string (prim_acc, null, false))/entry";
                resolved_api_url = url;

                // Update UI rows
                row_title.subtitle = @"$full_name ($prim_acc)";
                row_organism.subtitle = @"$org_name (Taxon ID: $taxon_id)";
                row_spec.subtitle = resolved_spec;

                resolve_status_label.label = "✔ Successfully resolved from UniProtKB";
                btn_inject_md.sensitive = true;
                btn_inject_r.sensitive = true;
                btn_inject_py.sensitive = true;
            } catch (GLib.Error e) {
                if (my_gen == request_gen && !(e is GLib.IOError.CANCELLED)) {
                    resolve_status_label.label = @"✖ Error: $(e.message)";
                    clear_resolved_cache ();
                }
            } finally {
                if (my_gen == request_gen) {
                    resolve_spinner.spinning = false;
                    resolve_spinner.visible = false;
                    btn_resolve.sensitive = true;
                }
            }
        }

        private async void resolve_ensembl_async (string query, GLib.Cancellable cancellable, uint64 my_gen) {
            string clean_q = query.strip ();
            string species = "homo_sapiens";
            string symbol = clean_q;
            int colon = clean_q.index_of (":");
            if (colon > 0 && colon + 1 < clean_q.length) {
                species = clean_q.substring (0, colon).strip ().down ().replace (" ", "_");
                symbol = clean_q.substring (colon + 1).strip ();
            }
            string escaped_q = GLib.Uri.escape_string (symbol, null, false);
            string url = @"https://rest.ensembl.org/lookup/symbol/$(GLib.Uri.escape_string (species, null, false))/$escaped_q?content-type=application/json";
            if (symbol.up ().has_prefix ("ENS")) {
                url = @"https://rest.ensembl.org/lookup/id/$(GLib.Uri.escape_string (symbol.up (), null, false))?content-type=application/json";
            }

            string? egress_err = null;
            if (!Core.EgressGuard.validate_url (url, "Ensembl Lookup", out egress_err)) {
                if (my_gen == request_gen) {
                    resolve_status_label.label = @"✖ $(egress_err ?? "Blocked by policy")";
                    clear_resolved_cache ();
                    resolve_spinner.spinning = false;
                    resolve_spinner.visible = false;
                    btn_resolve.sensitive = true;
                }
                return;
            }

            var msg = new Soup.Message ("GET", url);
            msg.request_headers.append ("Accept", "application/json");

            try {
                var bytes = yield http_session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
                if (msg.status_code != 200) {
                    throw new YavannaError.ENTITY_NOT_FOUND (@"Ensembl returned HTTP $(msg.status_code)");
                }

                string json_text = Core.PlatformUtils.bytes_to_string (bytes);
                var parser = new Json.Parser ();
                parser.load_from_data (json_text);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    throw new YavannaError.PARSE_ERROR ("Invalid JSON payload from Ensembl");
                }
                var obj = root.get_object ();

                string gene_id = json_get_string (obj, "id", query);
                string display_name = json_get_string (obj, "display_name", query);
                string assembly = json_get_string (obj, "assembly_name", "GRCh38");
                string seq_region = json_get_string (obj, "seq_region_name", "1");
                int64 start_pos = json_get_int (obj, "start", 0);
                int64 end_pos = json_get_int (obj, "end", 0);
                int64 strand = json_get_int (obj, "strand", 1);
                string strand_sym = (strand >= 0) ? "(+)" : "(-)";
                string raw_species = json_get_string (obj, "species", "homo_sapiens");
                string species_display = format_ensembl_species (raw_species);
                string species_url_seg = raw_species.length > 0
                    ? (raw_species.substring (0, 1).up () + raw_species.substring (1))
                    : "Homo_sapiens";

                resolved_db = "Ensembl";
                resolved_id = gene_id;
                resolved_name = display_name;
                resolved_spec = @"Chr $seq_region:$start_pos-$end_pos $strand_sym ($assembly)";
                resolved_canonical_url = @"https://www.ensembl.org/$(GLib.Uri.escape_string (species_url_seg, null, false))/Gene/Summary?g=$(GLib.Uri.escape_string (gene_id, null, false))";
                resolved_api_url = url;

                row_title.subtitle = @"$display_name ($gene_id)";
                row_organism.subtitle = (raw_species == "homo_sapiens") ? "Homo sapiens (Taxon ID: 9606)" : species_display;
                row_spec.subtitle = resolved_spec;

                resolve_status_label.label = "✔ Successfully resolved from Ensembl";
                btn_inject_md.sensitive = true;
                btn_inject_r.sensitive = true;
                btn_inject_py.sensitive = true;
            } catch (GLib.Error e) {
                if (my_gen == request_gen && !(e is GLib.IOError.CANCELLED)) {
                    resolve_status_label.label = @"✖ Error: $(e.message)";
                    clear_resolved_cache ();
                }
            } finally {
                if (my_gen == request_gen) {
                    resolve_spinner.spinning = false;
                    resolve_spinner.visible = false;
                    btn_resolve.sensitive = true;
                }
            }
        }

        private void clear_resolved_cache () {
            resolved_db = "";
            resolved_id = "";
            resolved_name = "";
            resolved_spec = "";
            resolved_canonical_url = "";
            resolved_api_url = "";
            row_title.subtitle = "—";
            row_organism.subtitle = "—";
            row_spec.subtitle = "—";
            btn_inject_md.sensitive = false;
            btn_inject_r.sensitive = false;
            btn_inject_py.sensitive = false;
        }

        private static string escape_md_link_text (string s) {
            return s.replace ("\\", "\\\\").replace ("[", "\\[").replace ("]", "\\]");
        }

        private void on_inject_md_clicked () {
            if (resolved_id.length == 0) return;
            string date_str = new GLib.DateTime.now_local ().format ("%Y-%m-%d");
            string safe_name = escape_md_link_text (resolved_name);
            string snippet = @"[**$safe_name** ($resolved_db:$resolved_id | $resolved_spec | Verified: $date_str)]($resolved_canonical_url)";
            insert_snippet_requested (snippet);
            this.popdown ();
        }

        private static string format_ensembl_species (string raw_species) {
            string cleaned = raw_species.strip ().replace ("_", " ");
            if (cleaned.length == 0) return "Unknown";
            return cleaned.substring (0, 1).up () + cleaned.substring (1);
        }

        private void on_inject_r_clicked () {
            if (resolved_id.length == 0) return;
            string clean_id = Core.PlatformUtils.sanitize_chunk_label (resolved_id, "entity");
            string snippet =
"""```{r yavanna-%s, message=FALSE}
# YAVANNA BIO-ENTITY PROVENANCE: %s:%s (%s)
entity_url <- "%s"
entity_json <- jsonlite::fromJSON(entity_url)
```
""".printf (clean_id, Core.PlatformUtils.strip_newlines (resolved_db), Core.PlatformUtils.strip_newlines (resolved_id), Core.PlatformUtils.strip_newlines (resolved_name), Core.PlatformUtils.escape_string_literal (resolved_api_url));
            insert_snippet_requested (snippet);
            this.popdown ();
        }

        private void on_inject_py_clicked () {
            if (resolved_id.length == 0) return;
            string clean_id = Core.PlatformUtils.sanitize_chunk_label (resolved_id, "entity");
            string snippet =
"""```{python}
#| label: yavanna-%s
# YAVANNA BIO-ENTITY PROVENANCE: %s:%s (%s)
import requests
resp = requests.get("%s", headers={"Accept": "application/json"}, timeout=10)
resp.raise_for_status()
entity_data = resp.json()
```
""".printf (clean_id, Core.PlatformUtils.strip_newlines (resolved_db), Core.PlatformUtils.strip_newlines (resolved_id), Core.PlatformUtils.strip_newlines (resolved_name), Core.PlatformUtils.escape_string_literal (resolved_api_url));
            insert_snippet_requested (snippet);
            this.popdown ();
        }

        // =====================================================================
        // TAB 2: RT-qPCR OLIGO / PRIMER CALCULATOR
        // =====================================================================
        private Gtk.Widget build_tab2_oligo () {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);

            box.append (new Gtk.Label ("5' → 3' Primer / Oligonucleotide Sequence:") {
                xalign = 0,
                css_classes = { "caption", "dim-label" }
            });

            oligo_entry = new Gtk.Entry () {
                placeholder_text = "e.g. 5'-CCTCTGTTCCACATACAGG-3' or AGCTTCG",
                hexpand = true
            };
            oligo_entry.changed.connect (() => {
                recalculate_oligo_metrics (oligo_entry.text);
            });
            box.append (oligo_entry);

            oligo_validation_label = new Gtk.Label ("Enter forward primer sequence (5' → 3')") {
                xalign = 0,
                css_classes = { "caption", "dim-label" }
            };
            box.append (oligo_validation_label);

            // Metrics Grid
            var metrics_frame = new Gtk.Frame (null);
            var grid = new Gtk.Grid () {
                row_spacing = 6,
                column_spacing = 16,
                margin_start = 12,
                margin_end = 12,
                margin_top = 10,
                margin_bottom = 10
            };

            grid.attach (new Gtk.Label ("Length (N):") { xalign = 0, css_classes = { "dim-label" } }, 0, 0);
            lbl_length_val = new Gtk.Label ("0 nt") { xalign = 0, css_classes = { "bold" } };
            grid.attach (lbl_length_val, 1, 0);

            grid.attach (new Gtk.Label ("GC Content:") { xalign = 0, css_classes = { "dim-label" } }, 2, 0);
            lbl_gc_val = new Gtk.Label ("0.0%") { xalign = 0, css_classes = { "bold" } };
            grid.attach (lbl_gc_val, 3, 0);

            grid.attach (new Gtk.Label ("Estimated Tm (50mM Na⁺):") { xalign = 0, css_classes = { "dim-label" } }, 0, 1);
            lbl_tm_val = new Gtk.Label ("0.0 °C") { xalign = 0, css_classes = { "bold" } };
            grid.attach (lbl_tm_val, 1, 1);

            grid.attach (new Gtk.Label ("Molecular Weight:") { xalign = 0, css_classes = { "dim-label" } }, 2, 1);
            lbl_mw_val = new Gtk.Label ("0.0 Da") { xalign = 0, css_classes = { "bold" } };
            grid.attach (lbl_mw_val, 3, 1);

            grid.attach (new Gtk.Label ("Reverse Complement:") { xalign = 0, css_classes = { "dim-label" } }, 0, 2);
            lbl_rev_comp_val = new Gtk.Label ("—") {
                xalign = 0,
                hexpand = true,
                ellipsize = Pango.EllipsizeMode.END,
                css_classes = { "bold", "monospace" }
            };
            grid.attach (lbl_rev_comp_val, 1, 2, 3, 1);

            metrics_frame.set_child (grid);
            box.append (metrics_frame);

            btn_inject_oligo = new Gtk.Button.with_label ("+ Insert Oligo Table") {
                sensitive = false,
                halign = Gtk.Align.END,
                css_classes = { "pill-button", "suggested-action" },
                margin_top = 4
            };
            btn_inject_oligo.clicked.connect (on_inject_oligo_clicked);
            box.append (btn_inject_oligo);

            return box;
        }

        private void recalculate_oligo_metrics (string raw_input) {
            // 1. Sanitize: uppercase, strip whitespace, quotes, dashes, and 5'/3' markers
            string clean = raw_input.up ()
                .replace ("5'", "")
                .replace ("3'", "")
                .replace ("-", "")
                .replace (" ", "")
                .replace ("\t", "")
                .replace ("\n", "")
                .replace ("\r", "");

            var valid_builder = new StringBuilder ();
            bool had_invalid = false;

            for (int i = 0; i < clean.length; i++) {
                char c = clean[i];
                if (is_iupac_base (c)) {
                    valid_builder.append_c (c);
                } else {
                    had_invalid = true;
                }
            }

            clean_sequence = valid_builder.str;
            int n = clean_sequence.length;
            oligo_length = n;

            if (n == 0) {
                lbl_length_val.label = "0 nt";
                lbl_gc_val.label = "0.0%";
                lbl_tm_val.label = "0.0 °C";
                lbl_mw_val.label = "0.0 Da";
                lbl_rev_comp_val.label = "—";
                btn_inject_oligo.sensitive = false;
                oligo_validation_label.label = had_invalid
                    ? "⚠ Invalid characters detected (allowed: A, T, U, G, C, and IUPAC N/R/Y/S/W/K/M/B/D/H/V)"
                    : "Enter forward primer sequence (5' → 3')";
                return;
            }

            // 2. Detect nucleic acid type (handles pure DNA, pure RNA, and mixed T/U oligos)
            bool has_t = clean_sequence.contains ("T");
            bool has_u = clean_sequence.contains ("U");
            oligo_is_rna = has_u && !has_t;
            oligo_is_mixed = has_u && has_t;

            double mw_a = oligo_is_rna ? 329.21 : (oligo_is_mixed ? 321.21 : 313.21);
            double mw_tu = oligo_is_rna ? 306.17 : (oligo_is_mixed ? 305.19 : 304.20);
            double mw_g = oligo_is_rna ? 345.21 : (oligo_is_mixed ? 337.21 : 329.21);
            double mw_c = oligo_is_rna ? 305.18 : (oligo_is_mixed ? 297.18 : 289.18);

            // 3. Fractional AT/GC counting and per-base MW across standard + IUPAC degenerate bases
            double frac_at = 0.0;
            double frac_gc = 0.0;
            double total_mw = 0.0;

            for (int i = 0; i < n; i++) {
                char c = clean_sequence[i];
                switch (c) {
                    case 'A':
                        frac_at += 1.0;
                        total_mw += mw_a;
                        break;
                    case 'T':
                        frac_at += 1.0;
                        total_mw += 304.20;
                        break;
                    case 'U':
                        frac_at += 1.0;
                        total_mw += 306.17;
                        break;
                    case 'G':
                        frac_gc += 1.0;
                        total_mw += mw_g;
                        break;
                    case 'C':
                        frac_gc += 1.0;
                        total_mw += mw_c;
                        break;
                    case 'R': // A or G
                        frac_at += 0.5; frac_gc += 0.5;
                        total_mw += 0.5 * (mw_a + mw_g);
                        break;
                    case 'Y': // C or T/U
                        frac_at += 0.5; frac_gc += 0.5;
                        total_mw += 0.5 * (mw_c + mw_tu);
                        break;
                    case 'S': // G or C
                        frac_gc += 1.0;
                        total_mw += 0.5 * (mw_g + mw_c);
                        break;
                    case 'W': // A or T/U
                        frac_at += 1.0;
                        total_mw += 0.5 * (mw_a + mw_tu);
                        break;
                    case 'K': // G or T/U
                        frac_at += 0.5; frac_gc += 0.5;
                        total_mw += 0.5 * (mw_g + mw_tu);
                        break;
                    case 'M': // A or C
                        frac_at += 0.5; frac_gc += 0.5;
                        total_mw += 0.5 * (mw_a + mw_c);
                        break;
                    case 'B': // C, G, or T/U
                        frac_at += 1.0 / 3.0; frac_gc += 2.0 / 3.0;
                        total_mw += (mw_c + mw_g + mw_tu) / 3.0;
                        break;
                    case 'D': // A, G, or T/U
                        frac_at += 2.0 / 3.0; frac_gc += 1.0 / 3.0;
                        total_mw += (mw_a + mw_g + mw_tu) / 3.0;
                        break;
                    case 'H': // A, C, or T/U
                        frac_at += 2.0 / 3.0; frac_gc += 1.0 / 3.0;
                        total_mw += (mw_a + mw_c + mw_tu) / 3.0;
                        break;
                    case 'V': // A, C, or G
                        frac_at += 1.0 / 3.0; frac_gc += 2.0 / 3.0;
                        total_mw += (mw_a + mw_c + mw_g) / 3.0;
                        break;
                    case 'N': // A, C, G, or T/U
                        frac_at += 0.5; frac_gc += 0.5;
                        total_mw += (mw_a + mw_c + mw_g + mw_tu) / 4.0;
                        break;
                }
            }

            // 4. GC Content
            oligo_gc_percent = (frac_gc / (double) n) * 100.0;

            // 5. Melting Temperature (Tm)
            double? nn_tm = compute_santalucia_nn_tm (clean_sequence, 0.05, 2.5e-7);
            if (nn_tm != null) {
                oligo_tm = nn_tm;
            } else if (n < 14) {
                // Wallace Rule fallback for short / degenerate oligos
                oligo_tm = 2.0 * frac_at + 4.0 * frac_gc;
            } else {
                // Salt-Adjusted Marmur-Doty fallback for degenerate / RNA oligos
                oligo_tm = 64.9 + 41.0 * ((frac_gc - 16.4) / (double) n);
            }

            // 6. Molecular Weight
            oligo_mw = total_mw - 61.96;
            if (oligo_mw < 0.0) oligo_mw = 0.0;

            // 7. 5' -> 3' Reverse Complement (IUPAC-aware; A->U only for pure RNA)
            var rev_comp_sb = new StringBuilder ();
            for (int i = n - 1; i >= 0; i--) {
                rev_comp_sb.append_c (iupac_complement (clean_sequence[i], oligo_is_rna));
            }
            reverse_complement = rev_comp_sb.str;

            // Update UI Labels
            lbl_length_val.label = @"$n nt";
            lbl_gc_val.label = "%.1f%%".printf (oligo_gc_percent);
            lbl_tm_val.label = "%.1f °C".printf (oligo_tm);
            lbl_mw_val.label = "%.1f Da".printf (oligo_mw);
            lbl_rev_comp_val.label = @"5'-$reverse_complement-3'";

            btn_inject_oligo.sensitive = (n >= 4);

            if (n < 4) {
                oligo_validation_label.label = "Enter at least 4 bases (A/T/U/G/C) to insert";
            } else if (had_invalid) {
                oligo_validation_label.label = "⚠ Stripped invalid characters. Cleaned sequence active.";
            } else if (oligo_gc_percent >= 40.0 && oligo_gc_percent <= 60.0 && oligo_tm >= 55.0 && oligo_tm <= 65.0) {
                oligo_validation_label.label = "✔ Optimal RT-qPCR parameters (40-60% GC, 55-65 °C Tm)";
            } else {
                oligo_validation_label.label = "Ready to insert oligo specification table";
            }
        }

        private void on_inject_oligo_clicked () {
            if (clean_sequence.length == 0) return;

            string table_snippet =
"""| Oligo Parameter | Specification |
| :--- | :--- |
| **Forward Sequence (5' → 3')** | `5'-%s-3'` |
| **Reverse Complement (5' → 3')** | `5'-%s-3'` |
| **Length ($N$)** | %d nt |
| **GC Content** | %.1f%% |
| **Estimated $T_m$ (50 mM Na⁺)** | %.1f °C |
| **Molecular Weight (%s)** | %.1f Da |
""".printf (
                clean_sequence,
                reverse_complement,
                oligo_length,
                oligo_gc_percent,
                oligo_tm,
                oligo_is_mixed ? "Mixed DNA/RNA" : (oligo_is_rna ? "ssRNA" : "ssDNA"),
                oligo_mw
            );

            insert_snippet_requested (table_snippet);
            this.popdown ();
        }

        /**
         * SantaLucia (1998) unified nearest-neighbor Tm (°C) with monovalent salt correction.
         * Returns null when the sequence is shorter than 8 nt or contains non-ACGT bases
         * so callers can fall back to Wallace / Marmur-Doty.
         */
        private static double? compute_santalucia_nn_tm (string seq, double na_conc_m = 0.05, double primer_conc_m = 2.5e-7) {
            int n = seq.length;
            if (n < 8) return null;

            for (int i = 0; i < n; i++) {
                char c = seq[i];
                if (c != 'A' && c != 'T' && c != 'G' && c != 'C') {
                    return null;
                }
            }

            // Initiation parameters (SantaLucia 1998, PNAS 95:1460-1465)
            double dh = 0.2;
            double ds = -5.7;

            // Nearest-neighbor steps (kcal/mol and cal/(mol*K))
            for (int i = 0; i < n - 1; i++) {
                string di = seq.substring (i, 2);
                switch (di) {
                    case "AA": case "TT": dh += -7.9; ds += -22.2; break;
                    case "AT":            dh += -7.2; ds += -20.4; break;
                    case "TA":            dh += -7.2; ds += -21.3; break;
                    case "CA": case "TG": dh += -8.5; ds += -22.7; break;
                    case "GT": case "AC": dh += -8.4; ds += -22.4; break;
                    case "CT": case "AG": dh += -7.8; ds += -21.0; break;
                    case "GA": case "TC": dh += -8.2; ds += -22.2; break;
                    case "CG":            dh += -10.6; ds += -27.2; break;
                    case "GC":            dh += -9.8; ds += -24.4; break;
                    case "GG": case "CC": dh += -8.0; ds += -19.9; break;
                }
            }

            // Terminal A/T penalties
            char first = seq[0];
            char last = seq[n - 1];
            if (first == 'A' || first == 'T') { dh += 2.3; ds += 4.1; }
            if (last == 'A' || last == 'T') { dh += 2.3; ds += 4.1; }

            // Symmetry correction for self-complementary oligos
            bool self_comp = true;
            for (int i = 0; i < n; i++) {
                if (iupac_complement (seq[i], false) != seq[n - 1 - i]) {
                    self_comp = false;
                    break;
                }
            }
            if (self_comp) {
                ds -= 1.4;
            }

            // Monovalent cation salt correction (SantaLucia 1998)
            double ds_salt = ds + 0.368 * (double) (n - 1) * GLib.Math.log (na_conc_m);
            double ct_factor = self_comp ? primer_conc_m : (primer_conc_m / 4.0);
            double denom = ds_salt + 1.987 * GLib.Math.log (ct_factor);
            if (denom == 0.0) return null;

            return (dh * 1000.0) / denom - 273.15;
        }

        private static bool is_iupac_base (char c) {
            switch (c) {
                case 'A': case 'T': case 'U': case 'G': case 'C':
                case 'N': case 'R': case 'Y': case 'S': case 'W':
                case 'K': case 'M': case 'B': case 'D': case 'H': case 'V':
                    return true;
                default:
                    return false;
            }
        }

        private static char iupac_complement (char c, bool is_rna) {
            switch (c) {
                case 'A': return is_rna ? 'U' : 'T';
                case 'T': return 'A';
                case 'U': return 'A';
                case 'G': return 'C';
                case 'C': return 'G';
                case 'R': return 'Y';
                case 'Y': return 'R';
                case 'S': return 'S';
                case 'W': return 'W';
                case 'K': return 'M';
                case 'M': return 'K';
                case 'B': return 'V';
                case 'V': return 'B';
                case 'D': return 'H';
                case 'H': return 'D';
                case 'N': return 'N';
                default: return c;
            }
        }
    }
}
