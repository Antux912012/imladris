// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

namespace palantir {

const char *get_python_worker_driver_script() {
    return R"PYDRIVER(
import io, os, sys, contextlib, binascii, traceback, tempfile

ctl_in = os.fdopen(3, "r", encoding="utf-8", errors="replace")
ctl_out = os.fdopen(4, "w", encoding="utf-8", buffering=1)
user_globals = {"__name__": "__main__"}

def hex_enc(s):
    if not s:
        return ""
    return binascii.hexlify(s.encode("utf-8", errors="replace")).decode("ascii")

def hex_dec(h):
    if not h:
        return ""
    return binascii.unhexlify(h.encode("ascii")).decode("utf-8", errors="replace")

def inspect_env():
    rows = []
    for k, v in list(user_globals.items()):
        if k.startswith("_"):
            continue
        tname = type(v).__name__
        dims = ""
        is_df = "0"
        cols = ""
        if hasattr(v, "shape"):
            dims = "x".join(str(x) for x in v.shape)
        elif hasattr(v, "__len__"):
            try:
                dims = str(len(v))
            except Exception:
                dims = ""
        if hasattr(v, "columns"):
            try:
                is_df = "1"
                cols = ",".join(str(c) for c in list(v.columns)[:50])
            except Exception:
                pass
        try:
            sz = str(sys.getsizeof(v))
        except Exception:
            sz = "0"
        rows.append("\t".join([k, tname, dims, sz, is_df, cols]))
    return "\n".join(rows)

ctl_out.write(f"READY|Python {sys.version.split()[0]}\n")
ctl_out.flush()

while True:
    try:
        line = ctl_in.readline()
    except KeyboardInterrupt:
        continue
    if not line:
        break
    parts = line.rstrip("\r\n").split("|")
    cmd = parts[0]
    if cmd == "QUIT":
        break
    elif cmd == "INSPECT":
        try:
            info = inspect_env()
        except Exception:
            info = ""
        ctl_out.write(f"INSPECT|{hex_enc(info)}\n")
        ctl_out.flush()
    elif cmd == "EXEC" and len(parts) >= 3:
        chunk_id = hex_dec(parts[1])
        code = hex_dec(parts[2])
        out_buf = io.StringIO()
        err_buf = io.StringIO()
        status = "ok"
        plot_hex = ""
        try:
            with contextlib.redirect_stdout(out_buf), contextlib.redirect_stderr(err_buf):
                exec(compile(code, "<imladris-chunk>", "exec"), user_globals)
        except KeyboardInterrupt:
            status = "interrupted"
            err_buf.write("Interrupted by user (SIGINT).")
        except BaseException:
            status = "error"
            traceback.print_exc(file=err_buf)
        if "matplotlib.pyplot" in sys.modules:
            try:
                plt = sys.modules["matplotlib.pyplot"]
                if plt.get_fignums():
                    svg_buf = io.BytesIO()
                    plt.savefig(svg_buf, format="svg", bbox_inches="tight")
                    plt.close("all")
                    plot_hex = binascii.hexlify(svg_buf.getvalue()).decode("ascii")
            except Exception:
                pass
        ctl_out.write(
            f"DONE|{chunk_id}|{status}|{hex_enc(out_buf.getvalue())}|{hex_enc(err_buf.getvalue())}|{plot_hex}\n"
        )
        ctl_out.flush()
)PYDRIVER";
}

} // namespace palantir
