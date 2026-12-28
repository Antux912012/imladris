// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Json;
using Imladris.Core;

namespace Imladris.Services {

    public enum DbEngineType {
        SQLITE = 0,
        DUCKDB = 1,
        POSTGRESQL = 2,
        MYSQL = 3;

        public string to_string_id () {
            switch (this) {
                case DUCKDB: return "duckdb";
                case POSTGRESQL: return "postgresql";
                case MYSQL: return "mysql";
                default: return "sqlite";
            }
        }

        public static DbEngineType from_string_id (string id) {
            switch (id.down ()) {
                case "duckdb": return DUCKDB;
                case "postgresql":
                case "postgres": return POSTGRESQL;
                case "mysql":
                case "mariadb": return MYSQL;
                default: return SQLITE;
            }
        }

        public string get_display_name () {
            switch (this) {
                case DUCKDB: return "DuckDB (Parquet / Arrow / CSV / SQLite)";
                case POSTGRESQL: return "PostgreSQL / OMOP CDM";
                case MYSQL: return "MySQL / MariaDB (UCSC / Ensembl)";
                default: return "SQLite3 (Local / .imladris-qual.db)";
            }
        }

        public bool is_local_file_engine () {
            return (this == SQLITE || this == DUCKDB);
        }
    }

    public class DbColumnSchema : GLib.Object {
        public string name { get; set; default = ""; }
        public string data_type { get; set; default = ""; }
        public bool nullable { get; set; default = true; }
        public bool is_pk { get; set; default = false; }
        public string bio_badge { get; set; default = ""; }

        public DbColumnSchema (string name, string data_type, bool nullable = true, bool is_pk = false) {
            this.name = name;
            this.data_type = data_type;
            this.nullable = nullable;
            this.is_pk = is_pk;
            this.bio_badge = detect_bio_badge (name);
        }

        private static string detect_bio_badge (string col_name) {
            string low = col_name.down ();
            if (low == "usubjid" || low == "subjid" || low == "studyid" || low == "cnsr" || low == "aval") return "CDISC";
            if (low.contains ("ensembl") || low == "gene_id" || low == "uniprot" || low == "rsid") return "BIO-ID";
            if (low == "chrom" || low == "seqname" || low == "start" || low == "end" || low == "strand") return "INTERVAL";
            if (low == "padj" || low == "log2foldchange" || low == "pvalue") return "DEG";
            return "";
        }
    }

    public class DbTableSchema : GLib.Object {
        public string name { get; set; default = ""; }
        public string table_type { get; set; default = "table"; } // "table", "view", "virtual_file"
        public Gee.ArrayList<DbColumnSchema> columns { get; set; default = new Gee.ArrayList<DbColumnSchema> (); }

        public DbTableSchema (string name, string table_type = "table") {
            this.name = name;
            this.table_type = table_type;
        }
    }

    public class DbConnectionProfile : GLib.Object {
        public string id { get; set; default = ""; }
        public string name { get; set; default = ""; }
        public DbEngineType engine { get; set; default = DbEngineType.SQLITE; }
        public string host { get; set; default = ""; }
        public int port { get; set; default = 0; }
        public string database { get; set; default = ""; }
        public string username { get; set; default = ""; }
        public bool read_only { get; set; default = true; }
        public bool ssl_enabled { get; set; default = true; }
        public string password_secret_key { get; set; default = ""; }

        public DbConnectionProfile (string id, string name, DbEngineType engine) {
            this.id = id;
            this.name = name;
            this.engine = engine;
        }
    }

    public class DbRow : GLib.Object {
        public string[] values { get; set; default = {}; }
        public DbRow (string[] values) {
            this.values = values;
        }
    }

    public class DbQueryResult : GLib.Object {
        public string[] columns { get; set; default = {}; }
        public Gee.ArrayList<DbRow> rows { get; set; default = new Gee.ArrayList<DbRow> (); }
        public int64 elapsed_ms { get; set; default = 0; }
        public int total_rows { get; set; default = 0; }
        public bool truncated { get; set; default = false; }
        public string status_message { get; set; default = ""; }
    }

    /**
     * Unified Database Management Service for Bioinformatics, Clinical Data Science,
     * and Computational Biostatistics (SQLite3, DuckDB, PostgreSQL, MySQL/MariaDB).
     */
    public class DatabaseService : GLib.Object {
        private static DatabaseService? _instance = null;

        public Gee.ArrayList<DbConnectionProfile> profiles { get; private set; default = new Gee.ArrayList<DbConnectionProfile> (); }
        public Gee.HashMap<string, Gee.ArrayList<DbTableSchema>> schema_cache { get; private set; default = new Gee.HashMap<string, Gee.ArrayList<DbTableSchema>> (); }

        public static DatabaseService get_default () {
            if (_instance == null) {
                _instance = new DatabaseService ();
            }
            return _instance;
        }

        private DatabaseService () {
            init_presets ();
        }

        private void init_presets () {
            var duckdb_mem = new DbConnectionProfile ("duckdb-workspace", "DuckDB Workspace (Parquet / CSV / Qual)", DbEngineType.DUCKDB);
            duckdb_mem.database = ":memory:";
            duckdb_mem.read_only = false;
            profiles.add (duckdb_mem);

            var ucsc = new DbConnectionProfile ("ucsc-hg38", "UCSC Genome Browser (hg38 Public MySQL)", DbEngineType.MYSQL);
            ucsc.host = "genome-mysql.soe.ucsc.edu";
            ucsc.port = 3306;
            ucsc.database = "hg38";
            ucsc.username = "genome";
            ucsc.read_only = true;
            ucsc.ssl_enabled = false;
            profiles.add (ucsc);

            var ensembl = new DbConnectionProfile ("ensembl-public", "Ensembl Core (ensembldb.ensembl.org)", DbEngineType.MYSQL);
            ensembl.host = "ensembldb.ensembl.org";
            ensembl.port = 3306;
            ensembl.database = "homo_sapiens_core_112_38";
            ensembl.username = "anonymous";
            ensembl.read_only = true;
            ensembl.ssl_enabled = false;
            profiles.add (ensembl);
        }

        public DbConnectionProfile add_file_connection (string file_path, DbEngineType engine, bool read_only = true) {
            string base_name = GLib.Path.get_basename (file_path);
            string id = "file-" + GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, file_path).substring (0, 12);
            foreach (var p in profiles) {
                if (p.id == id) return p;
            }
            var prof = new DbConnectionProfile (id, base_name, engine);
            prof.database = file_path;
            prof.read_only = read_only;
            profiles.add (prof);
            return prof;
        }

        public static void validate_egress (DbConnectionProfile profile) throws GLib.Error {
            var settings = SettingsManager.get_default ();
            if (profile.engine.is_local_file_engine ()) {
                return;
            }
            bool is_local_host = (profile.host == "localhost" || profile.host == "127.0.0.1" || profile.host == "::1" || profile.host == "");
            if (settings.is_airgapped () && !is_local_host) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    "Air-Gapped Mode blocks remote database connections to '%s'.".printf (profile.host)
                );
            }
            if (settings.phi_data_lock && !is_local_host) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    "PHI Data Lock blocks remote database connections to '%s'.".printf (profile.host)
                );
            }
        }

        public static bool is_write_statement (string sql) {
            // Strip SQL block/line comments and single-quoted literals so neither can bypass or false-trigger Read-Only Lock
            string cleaned = sql;
            try {
                cleaned = new GLib.Regex ("/\\*[\\s\\S]*?\\*/|--[^\\n]*|'(?:''|[^'])*'").replace (sql, -1, 0, " ");
            } catch (GLib.RegexError e) {}
            return GLib.Regex.match_simple (
                "(?i)(?:^|[;\\s(])(INSERT|UPDATE|DELETE|DROP|ALTER|TRUNCATE|CREATE|REPLACE|ATTACH|COPY|GRANT|REVOKE|INSTALL|LOAD|PRAGMA|VACUUM|CALL|EXEC)(?:[\\s(;]|$)",
                cleaned
            );
        }

        private static void validate_cli_arg (string val, string field_name) throws GLib.Error {
            if (val.strip ().has_prefix ("-")) {
                throw new GLib.IOError.INVALID_ARGUMENT (@"Invalid $field_name: leading '-' is not permitted.");
            }
        }

        public async Gee.ArrayList<DbTableSchema> introspect_schema_async (DbConnectionProfile profile, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress (profile);
            var tables = new Gee.ArrayList<DbTableSchema> ();

            if (profile.engine == DbEngineType.SQLITE) {
                string db_path = profile.database;
                yield run_sqlite_introspect_async (db_path, tables, cancellable);
            } else if (profile.engine == DbEngineType.DUCKDB) {
                yield run_duckdb_introspect_async (profile, tables, cancellable);
            } else if (profile.engine == DbEngineType.POSTGRESQL) {
                var res = yield execute_query_async (
                    profile,
                    "SELECT table_name, column_name, data_type, is_nullable FROM information_schema.columns WHERE table_schema = 'public' ORDER BY table_name, ordinal_position LIMIT 2000",
                    false, cancellable
                );
                group_columns_into_tables (res, tables);
            } else if (profile.engine == DbEngineType.MYSQL) {
                string db_name = profile.database.replace ("'", "''");
                var res = yield execute_query_async (
                    profile,
                    "SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, IS_NULLABLE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = '%s' ORDER BY TABLE_NAME, ORDINAL_POSITION LIMIT 2000".printf (db_name),
                    false, cancellable
                );
                group_columns_into_tables (res, tables);
            }

            schema_cache.set (profile.id, tables);
            return tables;
        }

        private void group_columns_into_tables (DbQueryResult res, Gee.ArrayList<DbTableSchema> tables) {
            var map = new Gee.HashMap<string, DbTableSchema> ();
            foreach (var r in res.rows) {
                var row = r.values;
                if (row.length < 3) continue;
                string tname = row[0];
                string cname = row[1];
                string dtype = row[2];
                bool nullable = (row.length >= 4) ? (row[3].up () == "YES") : true;
                if (!map.has_key (tname)) {
                    var ts = new DbTableSchema (tname, "table");
                    map.set (tname, ts);
                    tables.add (ts);
                }
                map.get (tname).columns.add (new DbColumnSchema (cname, dtype, nullable, false));
            }
        }

        private async void run_sqlite_introspect_async (string db_path, Gee.ArrayList<DbTableSchema> tables, Cancellable? cancellable) throws GLib.Error {
            GLib.Error? worker_err = null;
            GLib.SourceFunc cb = run_sqlite_introspect_async.callback;

            new GLib.Thread<void*> ("db-sqlite-introspect", () => {
                Sqlite.Database? db = null;
                int rc = Sqlite.Database.open_v2 (db_path, out db, Sqlite.OPEN_READONLY, null);
                if (rc != Sqlite.OK || db == null) {
                    worker_err = new GLib.IOError.FAILED ("Could not open SQLite database '%s'".printf (db_path));
                    GLib.Idle.add ((owned) cb);
                    return null;
                }
                db.exec ("PRAGMA busy_timeout=5000;");
                Sqlite.Statement? stmt = null;
                rc = db.prepare_v2 ("SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' ORDER BY name", -1, out stmt);
                if (rc == Sqlite.OK && stmt != null) {
                    while (stmt.step () == Sqlite.ROW) {
                        string tname = stmt.column_text (0) ?? "";
                        string ttype = stmt.column_text (1) ?? "table";
                        if (tname.length > 0) {
                            tables.add (new DbTableSchema (tname, ttype));
                        }
                    }
                }
                foreach (var tbl in tables) {
                    if (cancellable != null && cancellable.is_cancelled ()) {
                        worker_err = new GLib.IOError.CANCELLED ("SQLite introspection cancelled");
                        break;
                    }
                    string safe_t = tbl.name.replace ("\"", "\"\"");
                    Sqlite.Statement? cstmt = null;
                    if (db.prepare_v2 ("PRAGMA table_info(\"%s\")".printf (safe_t), -1, out cstmt) == Sqlite.OK && cstmt != null) {
                        while (cstmt.step () == Sqlite.ROW) {
                            string cname = cstmt.column_text (1) ?? "";
                            string dtype = cstmt.column_text (2) ?? "TEXT";
                            bool notnull = cstmt.column_int (3) != 0;
                            bool pk = cstmt.column_int (5) != 0;
                            tbl.columns.add (new DbColumnSchema (cname, dtype, !notnull, pk));
                        }
                    }
                }
                GLib.Idle.add ((owned) cb);
                return null;
            });

            yield;
            if (worker_err != null) throw worker_err;
        }

        private async void run_duckdb_introspect_async (DbConnectionProfile profile, Gee.ArrayList<DbTableSchema> tables, Cancellable? cancellable) throws GLib.Error {
            var res = yield execute_query_async (
                profile,
                "SELECT table_name, column_name, data_type, is_nullable FROM information_schema.columns WHERE table_schema = 'main' ORDER BY table_name, ordinal_position LIMIT 2000",
                false, cancellable
            );
            group_columns_into_tables (res, tables);
        }

        public async DbQueryResult execute_query_async (DbConnectionProfile profile, string sql, bool auto_limit = true, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress (profile);
            string clean_sql = sql.strip ();
            if (clean_sql.length == 0) {
                throw new GLib.IOError.INVALID_ARGUMENT ("SQL query is empty.");
            }
            if (profile.read_only && is_write_statement (clean_sql)) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    "Read-Only Lock is active on '%s': write statements (INSERT/UPDATE/DELETE/DROP) are blocked.".printf (profile.name)
                );
            }

            string exec_sql = clean_sql;
            while (exec_sql.has_suffix (";")) {
                exec_sql = exec_sql.substring (0, exec_sql.length - 1).strip ();
            }
            string up = exec_sql.up ();
            bool is_select_or_with = up.has_prefix ("SELECT ") || up.has_prefix ("SELECT\t") || up.has_prefix ("SELECT\n") || up.has_prefix ("WITH ") || up.has_prefix ("WITH\t") || up.has_prefix ("WITH\n");
            if (auto_limit && is_select_or_with && !up.contains (" LIMIT ")) {
                exec_sql += "\nLIMIT 1000";
            }

            int64 t0 = GLib.get_monotonic_time ();
            DbQueryResult result;
            if (profile.engine == DbEngineType.SQLITE) {
                result = yield execute_sqlite_async (profile, exec_sql, cancellable);
            } else if (profile.engine == DbEngineType.DUCKDB) {
                result = yield execute_duckdb_async (profile, exec_sql, cancellable);
            } else if (profile.engine == DbEngineType.POSTGRESQL) {
                result = yield execute_psql_async (profile, exec_sql, cancellable);
            } else {
                result = yield execute_mysql_async (profile, exec_sql, cancellable);
            }
            result.elapsed_ms = (GLib.get_monotonic_time () - t0) / 1000;
            append_audit_log (profile, exec_sql, result.total_rows);
            return result;
        }

        private async DbQueryResult execute_sqlite_async (DbConnectionProfile profile, string sql, Cancellable? cancellable) throws GLib.Error {
            var res = new DbQueryResult ();
            GLib.Error? worker_err = null;
            GLib.SourceFunc cb = execute_sqlite_async.callback;

            new GLib.Thread<void*> ("db-sqlite-query", () => {
                Sqlite.Database? db = null;
                int flags = profile.read_only ? Sqlite.OPEN_READONLY : (Sqlite.OPEN_READWRITE | Sqlite.OPEN_CREATE);
                int rc = Sqlite.Database.open_v2 (profile.database, out db, flags, null);
                if (rc != Sqlite.OK || db == null) {
                    worker_err = new GLib.IOError.FAILED ("SQLite open error for '%s'".printf (profile.database));
                    GLib.Idle.add ((owned) cb);
                    return null;
                }
                db.exec ("PRAGMA busy_timeout=5000;");
                if (profile.read_only) db.exec ("PRAGMA query_only=ON;");

                Sqlite.Statement? stmt = null;
                rc = db.prepare_v2 (sql, -1, out stmt);
                if (rc != Sqlite.OK || stmt == null) {
                    worker_err = new GLib.IOError.FAILED ("SQLite error: %s".printf (db.errmsg ()));
                    GLib.Idle.add ((owned) cb);
                    return null;
                }

                int ncols = stmt.column_count ();
                string[] cols = new string[ncols];
                for (int c = 0; c < ncols; c++) {
                    cols[c] = stmt.column_name (c) ?? "col_%d".printf (c);
                }
                res.columns = cols;

                while ((rc = stmt.step ()) == Sqlite.ROW) {
                    if (cancellable != null && cancellable.is_cancelled ()) {
                        worker_err = new GLib.IOError.CANCELLED ("SQLite query cancelled");
                        break;
                    }
                    if (res.rows.size >= 1000) {
                        res.truncated = true;
                        break;
                    }
                    string[] row = new string[ncols];
                    for (int c = 0; c < ncols; c++) {
                        row[c] = (stmt.column_type (c) == Sqlite.NULL) ? "NULL" : (stmt.column_text (c) ?? "");
                    }
                    res.rows.add (new DbRow (row));
                }
                if (rc != Sqlite.DONE && rc != Sqlite.ROW) {
                    worker_err = new GLib.IOError.FAILED ("SQLite execution error: %s".printf (db.errmsg ()));
                }
                res.total_rows = res.rows.size;
                GLib.Idle.add ((owned) cb);
                return null;
            });

            yield;
            if (worker_err != null) throw worker_err;
            return res;
        }

        private async DbQueryResult execute_duckdb_async (DbConnectionProfile profile, string sql, Cancellable? cancellable) throws GLib.Error {
            string? py = GLib.Environment.find_program_in_path ("python3");
            if (py == null) {
                throw new GLib.IOError.NOT_FOUND ("python3 (with duckdb) is required for DuckDB queries.");
            }
            string script = """
import json, sys
try:
    import duckdb
except ImportError:
    sys.stderr.write("Python 'duckdb' package not installed. Install with: pip install duckdb")
    sys.exit(2)
db_path = sys.argv[1]
query = sys.argv[2]
ro = (sys.argv[3] == "1")
lock_ext = (sys.argv[4] == "1")
con = duckdb.connect(db_path, read_only=ro) if db_path != ":memory:" else duckdb.connect(":memory:")
if lock_ext:
    con.execute("SET enable_external_access = false;")
cur = con.execute(query)
cols = [d[0] for d in cur.description] if cur.description else []
rows = cur.fetchmany(1001)
trunc = len(rows) > 1000
rows = rows[:1000]
out_rows = [[("NULL" if v is None else str(v)) for v in r] for r in rows]
print(json.dumps({"columns": cols, "rows": out_rows, "truncated": trunc}))
""";
            var settings = SettingsManager.get_default ();
            bool lock_ext = settings.is_airgapped () || settings.phi_data_lock;
            return yield run_json_query_subprocess ({ py, "-c", script, profile.database, sql, profile.read_only ? "1" : "0", lock_ext ? "1" : "0" }, cancellable);
        }

        private async DbQueryResult execute_psql_async (DbConnectionProfile profile, string sql, Cancellable? cancellable) throws GLib.Error {
            string? psql = GLib.Environment.find_program_in_path ("psql");
            if (psql == null) {
                throw new GLib.IOError.NOT_FOUND ("psql client was not found in PATH.");
            }
            validate_cli_arg (profile.host, "host");
            validate_cli_arg (profile.username, "username");
            validate_cli_arg (profile.database, "database");
            string[] argv = {
                psql, "-h", profile.host, "-p", (profile.port > 0 ? profile.port : 5432).to_string (),
                "-U", profile.username, "-d", profile.database, "-A", "-F", "\t", "-c", sql
            };
            var extra_env = new Gee.HashMap<string, string> ();
            if (profile.read_only) {
                extra_env.set ("PGOPTIONS", "-c default_transaction_read_only=on");
            }
            if (profile.ssl_enabled) {
                extra_env.set ("PGSSLMODE", "require");
            }
            return yield run_tsv_query_subprocess (argv, cancellable, extra_env);
        }

        private async DbQueryResult execute_mysql_async (DbConnectionProfile profile, string sql, Cancellable? cancellable) throws GLib.Error {
            string? mysql = GLib.Environment.find_program_in_path ("mysql");
            if (mysql == null) mysql = GLib.Environment.find_program_in_path ("mariadb");
            if (mysql == null) {
                throw new GLib.IOError.NOT_FOUND ("mysql/mariadb client was not found in PATH.");
            }
            validate_cli_arg (profile.host, "host");
            validate_cli_arg (profile.username, "username");
            validate_cli_arg (profile.database, "database");
            var argv_list = new Gee.ArrayList<string> ();
            argv_list.add (mysql);
            argv_list.add ("-h"); argv_list.add (profile.host);
            argv_list.add ("-P"); argv_list.add ((profile.port > 0 ? profile.port : 3306).to_string ());
            argv_list.add ("-u"); argv_list.add (profile.username);
            argv_list.add ("-D"); argv_list.add (profile.database);
            if (profile.ssl_enabled) {
                argv_list.add ("--ssl-mode=REQUIRED");
            }
            if (profile.read_only) {
                argv_list.add ("--init-command=SET SESSION TRANSACTION READ ONLY");
            }
            argv_list.add ("--batch");
            argv_list.add ("-e"); argv_list.add (sql);
            return yield run_tsv_query_subprocess (argv_list.to_array (), cancellable);
        }

        private async DbQueryResult run_json_query_subprocess (string[] argv, Cancellable? cancellable) throws GLib.Error {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            var proc = launcher.spawnv (argv);
            string out_s, err_s;
            yield proc.communicate_utf8_async (null, cancellable, out out_s, out err_s);
            if (!proc.get_successful ()) {
                throw new GLib.IOError.FAILED ("Database query failed: %s".printf (err_s.strip ()));
            }
            var parser = new Json.Parser ();
            parser.load_from_data (out_s, -1);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new GLib.IOError.INVALID_DATA ("Invalid JSON response from database worker.");
            }
            var obj = root.get_object ();
            var res = new DbQueryResult ();
            if (obj.has_member ("columns") && obj.get_member ("columns").get_node_type () == Json.NodeType.ARRAY) {
                var arr = obj.get_array_member ("columns");
                string[] cols = new string[arr.get_length ()];
                for (uint i = 0; i < arr.get_length (); i++) {
                    var enode = arr.get_element (i);
                    cols[i] = (enode != null && !enode.is_null ()) ? (enode.get_string () ?? "") : "";
                }
                res.columns = cols;
            }
            if (obj.has_member ("rows") && obj.get_member ("rows").get_node_type () == Json.NodeType.ARRAY) {
                var rarr = obj.get_array_member ("rows");
                for (uint i = 0; i < rarr.get_length (); i++) {
                    var rnode = rarr.get_element (i);
                    if (rnode == null || rnode.get_node_type () != Json.NodeType.ARRAY) continue;
                    var row_arr = rnode.get_array ();
                    string[] row = new string[row_arr.get_length ()];
                    for (uint j = 0; j < row_arr.get_length (); j++) {
                        var cnode = row_arr.get_element (j);
                        row[j] = (cnode != null && !cnode.is_null ()) ? (cnode.get_string () ?? "") : "NULL";
                    }
                    res.rows.add (new DbRow (row));
                }
            }
            res.truncated = obj.has_member ("truncated") && !obj.get_member ("truncated").is_null () && obj.get_boolean_member ("truncated");
            res.total_rows = res.rows.size;
            return res;
        }

        private async DbQueryResult run_tsv_query_subprocess (string[] argv, Cancellable? cancellable, Gee.HashMap<string, string>? extra_env = null) throws GLib.Error {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            if (extra_env != null) {
                foreach (var entry in extra_env.entries) {
                    launcher.setenv (entry.key, entry.value, true);
                }
            }
            var proc = launcher.spawnv (argv);
            string out_s, err_s;
            yield proc.communicate_utf8_async (null, cancellable, out out_s, out err_s);
            if (!proc.get_successful ()) {
                throw new GLib.IOError.FAILED ("Database query failed: %s".printf (err_s.strip ()));
            }
            var res = new DbQueryResult ();
            string[] lines = out_s.split ("\n");
            bool header_parsed = false;
            foreach (string raw in lines) {
                string line = raw.chomp ();
                if (line.length == 0) continue;
                if (!header_parsed) {
                    res.columns = line.split ("\t");
                    header_parsed = true;
                } else {
                    if (res.rows.size >= 1000) {
                        res.truncated = true;
                        break;
                    }
                    res.rows.add (new DbRow (line.split ("\t")));
                }
            }
            res.total_rows = res.rows.size;
            return res;
        }

        private static void append_audit_log (DbConnectionProfile profile, string sql, int row_count) {
            try {
                string dir = GLib.Path.build_filename (Environment.get_user_data_dir (), "imladris");
                GLib.DirUtils.create_with_parents (dir, 0700);
                string log_path = GLib.Path.build_filename (dir, "db_audit.jsonl");
                string sql_hash = GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, sql);
                string ts = new GLib.DateTime.now_utc ().format_iso8601 ();
                var builder = new Json.Builder ();
                builder.begin_object ();
                builder.set_member_name ("timestamp");
                builder.add_string_value (ts);
                builder.set_member_name ("profile");
                builder.add_string_value (profile.id);
                builder.set_member_name ("engine");
                builder.add_string_value (profile.engine.to_string_id ());
                builder.set_member_name ("sql_sha256");
                builder.add_string_value (sql_hash);
                builder.set_member_name ("rows");
                builder.add_int_value (row_count);
                builder.end_object ();

                var gen = new Json.Generator ();
                gen.set_root (builder.get_root ());
                string entry = gen.to_data (null) + "\n";
                var file = GLib.File.new_for_path (log_path);
                var stream = file.append_to (GLib.FileCreateFlags.PRIVATE);
                stream.write (entry.data);
                stream.close ();
            } catch (GLib.Error e) {
                GLib.debug ("DB audit log append skipped: %s", e.message);
            }
        }

        public static string build_quarto_sql_chunk (DbConnectionProfile profile, string sql) {
            return "```{sql}\n#| label: tbl-sql-query\n#| connection: con\n%s\n```\n".printf (sql.strip ());
        }

        private static string escape_quoted_literal (string s) {
            return s.replace ("\\", "\\\\").replace ("\"", "\\\"");
        }

        public static string build_r_dbi_chunk (DbConnectionProfile profile, string sql) {
            string esc_db = escape_quoted_literal (profile.database);
            string esc_sql = escape_quoted_literal (sql.strip ());
            string conn_code = (profile.engine == DbEngineType.DUCKDB)
                ? "con <- DBI::dbConnect(duckdb::duckdb(), dbdir = \"%s\", read_only = %s)".printf (esc_db, profile.read_only ? "TRUE" : "FALSE")
                : "con <- DBI::dbConnect(RSQLite::SQLite(), \"%s\")".printf (esc_db);
            return "```{r}\n#| label: db-query\nlibrary(DBI)\n%s\non.exit(DBI::dbDisconnect(con), add = TRUE)\ndf <- DBI::dbGetQuery(con, \"\n%s\n\")\nhead(df)\n```\n".printf (conn_code, esc_sql);
        }

        public static string build_python_db_chunk (DbConnectionProfile profile, string sql) {
            string esc_db = escape_quoted_literal (profile.database);
            string esc_sql = sql.strip ().replace ("\\", "\\\\").replace ("\"\"\"", "\\\"\\\"\\\"");
            if (profile.engine == DbEngineType.DUCKDB) {
                var settings = SettingsManager.get_default ();
                string ext_guard = (settings.is_airgapped () || settings.phi_data_lock)
                    ? "con.execute(\"SET enable_external_access = false;\")\n"
                    : "";
                return "```{python}\n#| label: py-duckdb-query\nimport duckdb\ncon = duckdb.connect(\"%s\", read_only=True)\n%sdf = con.execute(\"\"\"%s\"\"\").fetchdf()\nprint(df.head())\n```\n".printf (esc_db, ext_guard, esc_sql);
            }
            return "```{python}\n#| label: py-sqlite-query\nimport sqlite3, pandas as pd\nwith sqlite3.connect(\"%s\") as con:\n    df = pd.read_sql_query(\"\"\"%s\"\"\", con)\nprint(df.head())\n```\n".printf (esc_db, esc_sql);
        }
    }
}
