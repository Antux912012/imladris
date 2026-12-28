// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Cryptographic provenance attestation and manifest generation.
 *
 * Architectural Position:
 * Core reproducibility service. Calculates SHA-256 digests of manuscripts, environment
 * lockfiles, and extracted bioinformatics cloud provenance records.
 * Downstream consumers: Imladris.Window, Quarto render pipeline.
 * Upstream dependencies: glib-2.0, gio-2.0, json-glib-1.0.
 *
 * Concurrency Constraints:
 * Asynchronously calculates file checksums using GIO without blocking the UI loop.
 */

using GLib;
using Json;

namespace Imladris.Core {

    public class ProvenanceAttestationService : GLib.Object {

        public const string VERSION = "0.49.6";

        public static string compute_sha256_string (string content) {
            return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, content);
        }

        public static string? compute_sha256_file (string file_path) {
            if (!GLib.FileUtils.test (file_path, GLib.FileTest.IS_REGULAR)) {
                return null;
            }
            try {
                var file = GLib.File.new_for_path (file_path);
                var stream = file.read (null);
                var checksum = new GLib.Checksum (GLib.ChecksumType.SHA256);
                uint8[] buf = new uint8[65536];
                ssize_t n;
                while ((n = stream.read (buf, null)) > 0) {
                    checksum.update (buf, (size_t) n);
                }
                stream.close (null);
                return checksum.get_string ();
            } catch (GLib.Error e) {
                return null;
            }
        }

        public static async string? compute_sha256_file_async (string file_path, GLib.Cancellable? cancellable = null) {
            if (!GLib.FileUtils.test (file_path, GLib.FileTest.IS_REGULAR)) {
                return null;
            }
            string? result = null;
            SourceFunc cb = compute_sha256_file_async.callback;
            new GLib.Thread<void*> ("imladris-sha256", () => {
                if (cancellable == null || !cancellable.is_cancelled ()) {
                    result = compute_sha256_file (file_path);
                }
                GLib.Idle.add ((owned) cb);
                return null;
            });
            yield;
            return result;
        }

        /**
         * Generates deterministic JSON manifest <document>.provenance.lock.json.
         */
        public static async string generate_attestation_async (
            string document_path,
            string document_content,
            string project_dir
        ) throws GLib.Error {
            if (document_path.strip ().length == 0) {
                throw new IOError.INVALID_ARGUMENT ("document_path must not be empty");
            }
            var builder = new Json.Builder ();
            builder.begin_object ();

            builder.set_member_name ("schemaVersion");
            builder.add_string_value ("1.0");
            builder.set_member_name ("schema");
            builder.add_string_value ("imladris-provenance/v2");

            builder.set_member_name ("generator");
            builder.add_string_value ("Imladris Scientific Workbench " + VERSION);

            builder.set_member_name ("timestampUtc");
            builder.add_string_value (new GLib.DateTime.now_utc ().format_iso8601 ());

            // Manuscript Record
            string doc_hash = compute_sha256_string (document_content);
            builder.set_member_name ("manuscript");
            builder.begin_object ();
            builder.set_member_name ("path");
            builder.add_string_value (document_path);
            builder.set_member_name ("sha256");
            builder.add_string_value (doc_hash);
            builder.set_member_name ("lengthBytes");
            builder.add_int_value ((int64) document_content.length);
            builder.end_object ();

            // Environment Lockfiles
            builder.set_member_name ("environmentLocks");
            builder.begin_array ();

            string[] candidate_locks = {
                "renv.lock", "uv.lock", "requirements.txt", "environment.yml", "conda-lock.yml",
                "pixi.lock", "pyproject.toml", "Snakefile", "nextflow.config", "_quarto.yml",
                ".imladris-qual.db", "scripts/qual_stats.R", ".imladris/scripts/qual_stats.R"
            };
            var lock_digests = new GLib.StringBuilder ();
            lock_digests.append (doc_hash);

            foreach (var lock_name in candidate_locks) {
                string lock_path = GLib.Path.build_filename (project_dir, lock_name);
                string? hash = yield compute_sha256_file_async (lock_path);
                if (hash != null) {
                    builder.begin_object ();
                    builder.set_member_name ("file");
                    builder.add_string_value (lock_name);
                    builder.set_member_name ("sha256");
                    builder.add_string_value (hash);
                    builder.end_object ();
                    lock_digests.append_printf ("|%s:%s", lock_name, hash);
                }
            }

            // Hash .bib files in project_dir and project_dir/bibliography (sorted for deterministic digest)
            var bib_entries = new Gee.ArrayList<string> ();
            var bib_paths = new Gee.HashMap<string, string> ();
            string[] bib_search_dirs = { project_dir, GLib.Path.build_filename (project_dir, "bibliography") };
            foreach (var bdir in bib_search_dirs) {
                try {
                    var dir = GLib.File.new_for_path (bdir);
                    if (!dir.query_exists ()) continue;
                    var enumerator = yield dir.enumerate_children_async ("standard::name,standard::type", GLib.FileQueryInfoFlags.NONE, GLib.Priority.DEFAULT, null);
                    GLib.List<GLib.FileInfo> files_list;
                    while ((files_list = yield enumerator.next_files_async (32, GLib.Priority.DEFAULT, null)).length () > 0) {
                        foreach (var info in files_list) {
                            if (info.get_file_type () != GLib.FileType.REGULAR) continue;
                            string fname = info.get_name ();
                            if (!fname.down ().has_suffix (".bib")) continue;
                            string fpath = GLib.Path.build_filename (bdir, fname);
                            string rel_name = (bdir == project_dir) ? fname : GLib.Path.build_filename ("bibliography", fname);
                            if (!bib_paths.has_key (rel_name)) {
                                bib_entries.add (rel_name);
                                bib_paths.set (rel_name, fpath);
                            }
                        }
                    }
                } catch (GLib.Error e) {}
            }
            bib_entries.sort ((a, b) => { return GLib.strcmp (a, b); });
            foreach (string rel_name in bib_entries) {
                string? hash = yield compute_sha256_file_async (bib_paths.get (rel_name));
                if (hash != null) {
                    builder.begin_object ();
                    builder.set_member_name ("file");
                    builder.add_string_value (rel_name);
                    builder.set_member_name ("sha256");
                    builder.add_string_value (hash);
                    builder.end_object ();
                    lock_digests.append_printf ("|%s:%s", rel_name, hash);
                }
            }
            builder.end_array ();

            // Bio-Entity Provenance Records from Markdown
            builder.set_member_name ("externalBioEntities");
            builder.begin_array ();

            string[] lines = document_content.split ("\n");
            foreach (var l in lines) {
                string trimmed = l.strip ();
                if (trimmed.has_prefix ("# AREKYER PROVENANCE RECORD") ||
                    trimmed.has_prefix ("# YAVANNA BIO-ENTITY PROVENANCE:") ||
                    trimmed.has_prefix ("# TANIQUETIL ALPHAFOLD PROVENANCE:")) {
                    builder.begin_object ();
                    builder.set_member_name ("record");
                    builder.add_string_value (trimmed);
                    builder.end_object ();
                    lock_digests.append (trimmed);
                }
            }
            builder.end_array ();

            // Master Attestation Digest
            string master_attestation = compute_sha256_string (lock_digests.str);
            builder.set_member_name ("attestationDigest");
            builder.add_string_value (master_attestation);

            builder.end_object ();

            var generator = new Json.Generator ();
            generator.set_root (builder.get_root ());
            generator.pretty = true;
            string json_manifest = generator.to_data (null);

            // Write sidecar file next to document
            string manifest_path = document_path + ".provenance.lock.json";
            string? etag_out = null;
            var file = GLib.File.new_for_path (manifest_path);
            yield file.replace_contents_async (
                json_manifest.data,
                null,
                false,
                GLib.FileCreateFlags.REPLACE_DESTINATION,
                null,
                out etag_out
            );

            return manifest_path;
        }
    }
}
