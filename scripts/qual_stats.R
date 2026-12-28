#!/usr/bin/env Rscript
# SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
# SPDX-License-Identifier: Apache-2.0
#
# Imladris Qualitative Biostatistical Verification Bridge (.imladris/scripts/qual_stats.R)
# Computes Krippendorff's Alpha, Fisher's Exact Test, and Thematic Saturation Curves from .imladris-qual.db

args <- commandArgs(trailingOnly = TRUE)
db_path <- if (length(args) >= 1) args[1] else ".imladris-qual.db"

if (!requireNamespace("DBI", quietly = TRUE) || !requireNamespace("RSQLite", quietly = TRUE)) {
  stop("Install DBI and RSQLite to query .imladris-qual.db directly from R.")
}

con <- DBI::dbConnect(RSQLite::SQLite(), db_path)
on.exit(DBI::dbDisconnect(con), add = TRUE)

spans <- DBI::dbReadTable(con, "spans")
spans <- spans[!is.na(spans$coder_id) & nzchar(spans$coder_id) & !is.na(spans$code_id) & nzchar(spans$code_id), , drop = FALSE]
cat(sprintf("Loaded %d qualitative spans across %d coders.\n", nrow(spans), length(unique(spans$coder_id))))

if (nrow(spans) > 0 && length(unique(spans$coder_id)) >= 2) {
  if (!requireNamespace("irr", quietly = TRUE)) {
    warning("Package 'irr' is not installed; skipping Krippendorff's alpha and Fleiss' kappa. Install with install.packages('irr').")
  } else {
    occ <- ave(seq_len(nrow(spans)), paste(spans$coder_id, spans$file_path, spans$line_start, sep = "|"), FUN = seq_along) - 1L
    spans$unit <- ifelse(occ == 0L, paste(spans$file_path, spans$line_start, sep = ":"), sprintf("%s:%d#%d", spans$file_path, spans$line_start, occ))
    mat_df <- reshape(spans[, c("unit", "coder_id", "code_id")], idvar = "unit", timevar = "coder_id", direction = "wide")
    if (ncol(mat_df) >= 3) {
      rating_mat <- t(as.matrix(mat_df[, -1, drop = FALSE]))
      ka <- irr::kripp.alpha(rating_mat, method = "nominal")
      cat(sprintf("Krippendorff's alpha (nominal): %.6f (units = %d, raters = %d)\n", ka$value, ka$subjects, ka$raters))
      if (nrow(rating_mat) >= 2) {
        complete_df <- stats::na.omit(as.data.frame(t(rating_mat)))
        if (nrow(complete_df) > 0) {
          kf <- irr::kappam.fleiss(complete_df)
          cat(sprintf("Fleiss' kappa: %.6f (p = %.4g, complete units = %d)\n", kf$value, kf$p.value, nrow(complete_df)))
        } else {
          cat("Fleiss' kappa: skipped (no complete multi-rater units)\n")
        }
      }
    }
  }
}

if (nrow(spans) > 0) {
  # Two-sided Fisher's Exact Test across document/entity units (aligned with QualStatsEngine) + BH FDR
  ent_vals <- if ("entity_id" %in% names(spans) && !is.null(spans$entity_id)) spans$entity_id else rep(NA_character_, nrow(spans))
  units <- ifelse(!is.na(ent_vals) & nzchar(ent_vals), paste0(spans$file_path, "::", ent_vals), sprintf("%s::blk%d", spans$file_path, spans$line_start %/% 6L))
  codes <- sort(unique(spans$code_id))
  all_units <- unique(units)
  if (length(codes) >= 2 && length(all_units) >= 2) {
    res_list <- list()
    for (i in seq_len(length(codes) - 1)) {
      for (j in (i + 1):length(codes)) {
        has_a <- all_units %in% units[spans$code_id == codes[i]]
        has_b <- all_units %in% units[spans$code_id == codes[j]]
        tbl <- matrix(c(sum(has_a & has_b), sum(has_a & !has_b), sum(!has_a & has_b), sum(!has_a & !has_b)), nrow = 2, byrow = TRUE)
        ft <- stats::fisher.test(tbl, alternative = "two.sided")
        res_list[[length(res_list) + 1L]] <- data.frame(
          code_a = codes[i], code_b = codes[j], co = tbl[1, 1],
          or = unname(ft$estimate), ci_low = ft$conf.int[1], ci_high = ft$conf.int[2], p = ft$p.value
        )
      }
    }
    enr_df <- do.call(rbind, res_list)
    enr_df$q_bh <- stats::p.adjust(enr_df$p, method = "BH")
    enr_df <- enr_df[order(enr_df$p), , drop = FALSE]
    print(enr_df, row.names = FALSE)
  }

  docs <- unique(spans$file_path)
  seen <- character(0)
  sat <- data.frame(doc_idx = seq_along(docs), doc = basename(docs), cumulative_codes = integer(length(docs)))
  for (i in seq_along(docs)) {
    seen <- union(seen, spans$code_id[spans$file_path == docs[i]])
    sat$cumulative_codes[i] <- length(seen)
  }
  print(sat)
}
