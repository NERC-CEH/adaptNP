# fill gaps; "previous" holds the last value for up to max_gap seconds
.fill_gaps <- function(t, v, method, max_gap) {
  ok <- is.finite(v)
  if (method == "none" || sum(ok) < 1L) return(v)
  tt <- t[ok]; vv <- v[ok]
  if (method == "previous") {
    i   <- findInterval(t, tt)                       # last sample at or before t (0 = none yet)
    f   <- ifelse(i >= 1L, vv[pmax(i, 1L)], NA_real_)
    age <- t - tt[pmax(i, 1L)]                       # time since that sample
    f[!ok & (i < 1L | age > max_gap)] <- NA_real_
    return(f)
  }
  if (sum(ok) < 2L) return(v)
  f <- stats::approx(tt, vv, xout = t, method = "linear", rule = 1, ties = mean)$y
  if (is.finite(max_gap)) {
    i   <- findInterval(t, tt)
    gap <- tt[pmin(i + 1L, length(tt))] - tt[pmax(i, 1L)]
    f[!ok & gap > max_gap] <- NA_real_               # gap between bracketing samples too long
  }
  f
}

# per-day components of the load (kg), coverage, and the reference load
.load_days <- function(time, C, Q, start, end, fill, max_gap, C_ref = NULL) {
  if (is.unsorted(time)) stop("`time` must be sorted.", call. = FALSE)
  if (length(C) != length(time) || length(Q) != length(time))
    stop("`time`, `C` and `Q` must have the same length.", call. = FALSE)
  t  <- as.numeric(time); dt <- c(diff(t), stats::median(diff(t)))
  in_win <- time >= start & (if (is.null(end)) TRUE else time < end)
  Cf <- .fill_gaps(t, C, fill, max_gap); Qf <- .fill_gaps(t, Q, fill, max_gap)
  kg  <- Cf * Qf * dt / 1000                          # mg/L * m3/s * s = g -> kg
  cov <- in_win & is.finite(kg)
  ref <- if (is.null(C_ref)) rep(0, length(t)) else
    ifelse(in_win & is.finite(C_ref * Qf), C_ref * Qf * dt / 1000, 0)
  comp <- cbind(kg   = ifelse(cov, kg, 0),
                tcov = ifelse(cov, dt, 0),
                ttot = ifelse(in_win, dt, 0),
                vcov = ifelse(cov, Qf * dt, 0),
                vtot = ifelse(in_win & is.finite(Qf), Qf * dt, 0),
                ref  = ref)
  D <- rowsum(comp, group = format(time, "%Y-%m-%d"), reorder = TRUE)
  D[D[, "ttot"] > 0, , drop = FALSE]
}

.load_from <- function(S, scale) {
  obs <- S[["kg"]]; ct <- S[["tcov"]] / S[["ttot"]]; cv <- S[["vcov"]] / S[["vtot"]]
  c(load = switch(scale, none = obs, time = obs / ct, flow = obs / cv),
    obs = obs, ct = ct, cv = cv)
}

.block_days_idx <- function(nd, l, nb) {
  s <- sample.int(nd - l + 1L, nb, replace = TRUE)
  as.vector(outer(0:(l - 1L), s, "+"))[seq_len(nd)]
}


#' Load from a time series with missing data, with a paired bootstrap CI
#'
#' @param time Sorted `POSIXct`. @param C Concentration (mg/L). @param Q Flow (m3/s).
#' @param fill `"none"`, `"linear"` or `"previous"` (`"step"` is an alias).
#' @param max_gap Seconds. For `"linear"`, the longest gap between bracketing
#'   samples that is filled; for `"previous"`, how long a value is held.
#' @param scale `"none"`, `"time"` or `"flow"` (see earlier notes: scaling up for
#'   periods still missing).
#' @param C_ref Full-resolution concentration (the reference). Needed for `ci`.
#' @param ci Paired block bootstrap over days: the same blocks of days are
#'   resampled for the series and the reference, so day-to-day variability
#'   cancels and the CI describes the sub-sampling error.
#' @param block_days Block length in days. @param R Resamples.
#' @return Named vector: load, observed load, coverage, reference load,
#'   difference, % error, and (with `ci`) their CIs; `attr(, "draws")` holds the draws.
#' @export
load_missing <- function(time, C, Q, start = min(time), end = NULL,
                         fill = c("none", "linear", "previous", "step"), max_gap = Inf,
                         scale = c("none", "time", "flow"),
                         C_ref = NULL, ci = FALSE, R = 2000, block_days = 7,
                         conf = 0.95, seed = NULL) {
  fill <- match.arg(fill); scale <- match.arg(scale)
  if (fill == "step") fill <- "previous"
  if (ci && is.null(C_ref))
    stop("`ci = TRUE` is a paired bootstrap and needs `C_ref` (the full-resolution record).",
         call. = FALSE)
  D <- .load_days(time, C, Q, start, end, fill, max_gap, C_ref)
  p <- .load_from(colSums(D), scale)
  out <- c(load_kg = p[["load"]], load_kg_observed = p[["obs"]],
           coverage_time = p[["ct"]], coverage_volume = p[["cv"]])
  if (!is.null(C_ref)) {
    ref <- sum(D[, "ref"])
    out <- c(out, load_kg_ref = ref, diff_kg = p[["load"]] - ref,
             pct_error = 100 * (p[["load"]] - ref) / ref)
  }
  if (ci) {
    if (!is.null(seed)) set.seed(seed)
    nd <- nrow(D); l <- min(block_days, nd); nb <- ceiling(nd / l)
    if (nd < 2 * l) warning("Fewer than two blocks of days: the CI is unreliable.", call. = FALSE)
    draws <- t(vapply(seq_len(R), function(r) {
      idx <- .block_days_idx(nd, l, nb)
      ld  <- .load_from(colSums(D[idx, , drop = FALSE]), scale)[["load"]]
      rf  <- sum(D[idx, "ref"])
      c(diff_kg = ld - rf, pct_error = 100 * (ld - rf) / rf)
    }, numeric(2)))
    a <- (1 - conf) / 2
    q <- apply(draws, 2, stats::quantile, probs = c(a, 1 - a), na.rm = TRUE)
    out <- c(out, diff_kg_lo = q[1, 1], diff_kg_hi = q[2, 1],
             pct_error_lo = q[1, 2], pct_error_hi = q[2, 2])
    attr(out, "draws") <- draws
  }
  out
}


# #' Compare several sub-sampling schemes against the full record (shared blocks)
# #'
# #' @param C_list Named list (or data frame) of sub-sampled concentration vectors.
# #' @param benchmark Optional name of a scheme (e.g. the fixed-interval one): adds
# #'   the CI of |% error| of each scheme minus |% error| of the benchmark
# #'   (negative = closer to the full load).
# #' @inheritParams load_missing
# #' @return List with `table` (one row per scheme) and `draws` (R x scheme % errors).
# #' @export
# load_compare <- function(time, C_list, Q, C_ref, benchmark = NULL,
#                          start = min(time), end = NULL,
#                          fill = c("linear", "previous", "step", "none"), max_gap = Inf,
#                          scale = c("none", "time", "flow"),
#                          R = 2000, block_days = 7, conf = 0.95, seed = NULL) {
#   fill <- match.arg(fill); scale <- match.arg(scale)
#   if (fill == "step") fill <- "previous"
#   C_list <- as.list(C_list); nm <- names(C_list)
#   Ds <- lapply(C_list, function(C) .load_days(time, C, Q, start, end, fill, max_gap, C_ref))
#   nd <- nrow(Ds[[1]]); l <- min(block_days, nd); nb <- ceiling(nd / l)
#   if (nd < 2 * l) warning("Fewer than two blocks of days: CIs are unreliable.", call. = FALSE)
#   ref_d <- Ds[[1]][, "ref"]                         # identical for every scheme
#   loads <- vapply(Ds, function(D) .load_from(colSums(D), scale)[["load"]], numeric(1))
#   covt  <- vapply(Ds, function(D) sum(D[, "tcov"]) / sum(D[, "ttot"]), numeric(1))
#   pe0   <- 100 * (loads - sum(ref_d)) / sum(ref_d)

#   if (!is.null(seed)) set.seed(seed)
#   PE <- t(vapply(seq_len(R), function(r) {
#     idx <- .block_days_idx(nd, l, nb)               # the same blocks for every scheme
#     rf  <- sum(ref_d[idx])
#     100 * (vapply(Ds, function(D) .load_from(colSums(D[idx, , drop = FALSE]), scale)[["load"]],
#                   numeric(1)) - rf) / rf
#   }, numeric(length(Ds))))
#   colnames(PE) <- nm
#   a <- (1 - conf) / 2
#   q <- apply(PE, 2, stats::quantile, probs = c(a, 1 - a), na.rm = TRUE)

#   tab <- data.frame(scheme = nm, load_kg = loads, coverage_time = covt,
#                     pct_error = pe0, pct_error_lo = q[1, ], pct_error_hi = q[2, ],
#                     row.names = NULL)
#   if (!is.null(benchmark)) {
#     dabs <- abs(PE) - abs(PE[, benchmark])
#     dq   <- apply(dabs, 2, stats::quantile, probs = c(a, 1 - a), na.rm = TRUE)
#     tab$abs_err_minus_bench    <- abs(pe0) - abs(pe0[benchmark])
#     tab$abs_err_minus_bench_lo <- dq[1, ]
#     tab$abs_err_minus_bench_hi <- dq[2, ]
#   }
#   list(table = tab, draws = PE)
# }