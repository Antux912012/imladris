// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include <string>

namespace palantir {

const char *get_r_worker_driver_script() {
    return R"RDRIVER({
.palantir_ctl_in <- file("/dev/fd/3", open = "r", blocking = TRUE)
.palantir_ctl_out <- file("/dev/fd/4", open = "w", blocking = TRUE)

.palantir_hex_decode <- function(h) {
  if (length(h) == 0L || is.na(h) || !nzchar(h)) return("")
  n <- nchar(h)
  if (n %% 2L != 0L) return("")
  raw_bytes <- as.raw(strtoi(substring(h, seq(1L, n, by = 2L), seq(2L, n, by = 2L)), base = 16L))
  rawToChar(raw_bytes)
}

.palantir_hex_encode <- function(s) {
  if (length(s) == 0L || is.na(s) || !nzchar(s)) return("")
  paste(sprintf("%02x", as.integer(charToRaw(s))), collapse = "")
}

.palantir_inspect_env <- function() {
  nms <- ls(envir = .GlobalEnv, all.names = FALSE)
  rows <- character(0)
  for (nm in nms) {
    obj <- get(nm, envir = .GlobalEnv)
    cls <- paste(class(obj), collapse = ",")
    dims <- if (!is.null(dim(obj))) paste(dim(obj), collapse = "x") else as.character(length(obj))
    is_df <- if (is.data.frame(obj)) "1" else "0"
    cols <- if (is.data.frame(obj)) paste(colnames(obj), collapse = ",") else ""
    sz <- as.character(as.numeric(object.size(obj)))
    rows <- c(rows, paste(nm, cls, dims, sz, is_df, cols, sep = "\t"))
  }
  paste(rows, collapse = "\n")
}

cat(paste0("READY|", R.version.string, "\n"), file = .palantir_ctl_out)
flush(.palantir_ctl_out)

repeat {
  line <- tryCatch(
    readLines(.palantir_ctl_in, n = 1L, warn = FALSE),
    interrupt = function(e) "__PALANTIR_INT__"
  )
  if (identical(line, "__PALANTIR_INT__")) next
  if (length(line) == 0L) break
  parts <- strsplit(line, "|", fixed = TRUE)[[1L]]
  cmd <- parts[1L]

  if (identical(cmd, "QUIT")) {
    break
  } else if (identical(cmd, "INSPECT")) {
    info <- tryCatch(.palantir_inspect_env(), error = function(e) "")
    cat(paste0("INSPECT|", .palantir_hex_encode(info), "\n"), file = .palantir_ctl_out)
    flush(.palantir_ctl_out)
  } else if (identical(cmd, "EXEC") && length(parts) >= 3L) {
    chunk_id <- .palantir_hex_decode(parts[2L])
    code <- .palantir_hex_decode(parts[3L])
    prev_dev <- dev.cur()
    status <- "ok"
    err_msg <- ""
    out_buf <- character(0)
    con <- textConnection("out_buf", "w", local = TRUE)
    sink(con)
    tryCatch(
      {
        exprs <- parse(text = code)
        for (e in exprs) {
          res <- withVisible(eval(e, envir = .GlobalEnv))
          if (res$visible) {
            print(res$value)
          }
        }
      },
      interrupt = function(e) {
        status <<- "interrupted"
        err_msg <<- "Interrupted by user (SIGINT)."
      },
      error = function(e) {
        status <<- "error"
        err_msg <<- conditionMessage(e)
      }
    )
    sink()
    close(con)
    out_text <- paste(out_buf, collapse = "\n")
    plot_b64 <- ""
    cur_dev <- dev.cur()
    if (cur_dev != prev_dev && cur_dev > 1L) {
      tmp_svg <- tempfile(pattern = "imladris-plot-", fileext = ".svg")
      tryCatch({
        dev.copy(svg, file = tmp_svg, width = 7, height = 4.5)
        dev.off()
        if (file.exists(tmp_svg) && file.info(tmp_svg)$size > 100) {
          raw_svg <- readBin(tmp_svg, what = "raw", n = file.info(tmp_svg)$size)
          plot_b64 <- paste(sprintf("%02x", as.integer(raw_svg)), collapse = "")
          unlink(tmp_svg)
        }
      }, error = function(e) {}, finally = {
        while (dev.cur() > prev_dev && dev.cur() > 1L) {
          tryCatch(dev.off(), error = function(e) {})
        }
      })
    }
    cat(paste0("DONE|", chunk_id, "|", status, "|", .palantir_hex_encode(out_text), "|", .palantir_hex_encode(err_msg), "|", plot_b64, "\n"), file = .palantir_ctl_out)
    flush(.palantir_ctl_out)
  }
}
})RDRIVER";
}

} // namespace palantir
