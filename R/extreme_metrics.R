#' Extreme Recall
#'
#' Computes the proportion of observations exceeding a specified
#' percentile threshold that were retained in the sampled dataset.
#'
#' Extreme Recall quantifies the ability of a sampling strategy to
#' capture observations in the upper tail of the distribution.
#'
#' @param full_values Numeric vector containing the complete time series.
#' @param sampled_mask Logical vector indicating sampled observations.
#' Must have the same length as `full_values`.
#' @param percentile Percentile threshold used to define extreme
#' observations. Default is 0.99 (P99).
#' @param inclusive Logical indicating whether values equal to the
#' threshold should be counted as extreme. Default is `FALSE`.
#'
#' @return Numeric value between 0 and 1.
#'
#' @examples
#' x <- rnorm(1000)
#' mask <- runif(1000) < 0.1
#'
#' extreme_recall(x, mask)
#' extreme_recall(x, mask, percentile = 0.95)
#'
#' @export
extreme_recall <- function(
  full_values,
  sampled_mask,
  percentile = 0.99,
  inclusive = FALSE
) {

  stopifnot(
    length(full_values) == length(sampled_mask),
    is.logical(sampled_mask)
  )

  threshold <- stats::quantile(
    full_values,
    probs = percentile,
    na.rm = TRUE
  )

  extreme_mask <- if (inclusive) {
    full_values >= threshold
  } else {
    full_values > threshold
  }

  n_extreme <- sum(extreme_mask, na.rm = TRUE)

  if (n_extreme == 0) {
    return(NA_real_)
  }

  sum(extreme_mask & sampled_mask, na.rm = TRUE) /
    n_extreme
}

#' Oversampling Factor
#'
#' Computes the enrichment of extreme observations in the sampled
#' dataset relative to the overall sampling frequency.
#'
#' Values greater than one indicate preferential sampling of
#' extreme observations. A value of one corresponds to uniform
#' random sampling.
#'
#' @param full_values Numeric vector containing the complete time series.
#' @param sampled_mask Logical vector indicating sampled observations.
#' @param percentile Percentile threshold used to define extremes.
#' Default is 0.99 (P99).
#'
#' @return Numeric value greater than or equal to zero.
#'
#' @examples
#' x <- rnorm(1000)
#' mask <- runif(1000) < 0.1
#'
#' oversampling_factor(x, mask)
#'
#' @export
oversampling_factor <- function(
  full_values,
  sampled_mask,
  percentile = 0.99
) {

  stopifnot(
    length(full_values) == length(sampled_mask),
    is.logical(sampled_mask)
  )

  recall <- extreme_recall(
    full_values = full_values,
    sampled_mask = sampled_mask,
    percentile = percentile
  )

  # restrict to rows with valid data, so denominator matches
  # the population that recall's numerator is drawn from
  valid <- !is.na(full_values)
  sampling_fraction <- mean(sampled_mask[valid], na.rm = TRUE)

  recall / sampling_fraction
}

#' Tail-Weighted Recall
#'
#' Computes recall weighted by empirical percentile rank.
#'
#' Each observation is assigned a weight proportional to
#' percentile_rank ^ alpha, such that increasingly extreme
#' observations contribute more strongly to the final score.
#'
#' When alpha = 1, weights increase linearly with percentile rank.
#' Larger values of alpha increasingly emphasise the upper tail.
#'
#' @param full_values Numeric vector containing the complete time series.
#' @param sampled_mask Logical vector indicating sampled observations.
#' @param alpha Positive weighting exponent. Default is 2.
#'
#' @return Numeric value between 0 and 1.
#'
#' @examples
#' x <- rnorm(1000)
#' mask <- runif(1000) < 0.1
#'
#' tail_weighted_recall(x, mask)
#' tail_weighted_recall(x, mask, alpha = 5)
#'
#' @export
tail_weighted_recall <- function(
  full_values,
  sampled_mask,
  alpha = 2
) {

  stopifnot(
    length(full_values) == length(sampled_mask),
    is.logical(sampled_mask),
    alpha > 0
  )

  ranks <- rank(
    full_values,
    ties.method = "average",
    na.last = "keep"
  )

  percentiles <-
    (ranks - 1) /
    (sum(!is.na(full_values)) - 1)

  weights <- percentiles ^ alpha

  sum(weights[sampled_mask], na.rm = TRUE) /
    sum(weights, na.rm = TRUE)
}

#' Percentile Exposure
#'
#' Computes the mean empirical percentile rank of sampled
#' observations.
#'
#' Values near 0.5 indicate approximately uniform sampling
#' across the full distribution. Values greater than 0.5
#' indicate preferential sampling of larger observations.
#'
#' @param full_values Numeric vector containing the complete time series.
#' @param sampled_mask Logical vector indicating sampled observations.
#'
#' @return Numeric value between 0 and 1.
#'
#' @examples
#' x <- rnorm(1000)
#' mask <- runif(1000) < 0.1
#'
#' percentile_exposure(x, mask)
#'
#' @export
percentile_exposure <- function(
  full_values,
  sampled_mask
) {

  stopifnot(
    length(full_values) == length(sampled_mask),
    is.logical(sampled_mask)
  )

  ranks <- rank(
    full_values,
    ties.method = "average",
    na.last = "keep"
  )

  percentiles <-
    (ranks - 1) /
    (sum(!is.na(full_values)) - 1)

  mean(percentiles[sampled_mask], na.rm = TRUE)
}

#' Extreme Sampling Metrics
#'
#' Computes a suite of metrics for evaluating how effectively a
#' sampling strategy captures extreme observations.
#'
#' @param full_values Numeric vector containing the complete time series.
#' @param sampled_mask Logical vector indicating sampled observations.
#' @param percentile Percentile threshold used by Extreme Recall
#' and Oversampling Factor. Default is 0.99.
#' @param alpha Weighting exponent used by Tail-Weighted Recall.
#' Default is 2.
#'
#' @return A tibble with one row containing:
#' \describe{
#'   \item{extreme_recall}{Extreme Recall score}
#'   \item{oversampling_factor}{Oversampling Factor}
#'   \item{tail_weighted_recall}{Tail-Weighted Recall}
#'   \item{percentile_exposure}{Percentile Exposure}
#'   \item{percentile}{Percentile threshold used}
#'   \item{alpha}{Tail-weighting exponent used}
#' }
#'
#' @export
extreme_sampling_metrics <- function(
  full_values,
  sampled_mask,
  percentile = 0.99,
  alpha = 2
) {

  if (anyNA(sampled_mask)) {
    stop(
      "`sampled_mask` contains NA value(s) at position(s): ",
      paste(which(is.na(sampled_mask)), collapse = ", "),
      ". Masks must be fully TRUE/FALSE with no NA before being ",
      "passed to extreme_sampling_metrics() -- ",
      "coerce NA to FALSE upstream if missingness should be treated ",
      "as 'not sampled', e.g. `mask[is.na(mask)] <- FALSE`."
    )
  }

  tibble::tibble(
    percentile = percentile,
    alpha = alpha,
    extreme_recall = extreme_recall(
      full_values,
      sampled_mask,
      percentile
    ),
    oversampling_factor = oversampling_factor(
      full_values,
      sampled_mask,
      percentile
    ),
    tail_weighted_recall = tail_weighted_recall(
      full_values,
      sampled_mask,
      alpha
    ),
    percentile_exposure = percentile_exposure(
      full_values,
      sampled_mask
    )
  )
}

#' Goodness-of-fit metrics between a reconstruction and the benchmark
#'
#' Computes RMSE, MAE, bias, percent bias, Nash-Sutcliffe efficiency and
#' Kling-Gupta efficiency over the points where both series are available.
#'
#' @param sim Numeric vector: reconstructed (simulated) values.
#' @param obs Numeric vector: full-record (benchmark) values.
#'
#' @return Named numeric vector: `n_eval`, `RMSE`, `MAE`, `Bias`, `PBIAS`,
#'   `NSE`, `KGE`, `KGE_alpha`, `KGE_beta`.
#'
#' @details
#' Errors are `sim - obs`, so positive bias means the reconstruction
#' over-estimates. `PBIAS = 100 * sum(sim - obs) / sum(obs)`. Note that some
#' hydrological texts define percent bias with the opposite sign.
#'
#' `KGE = 1 - sqrt((r - 1)^2 + (alpha - 1)^2 + (beta - 1)^2)` where `r` is the
#' Pearson correlation, `alpha = sd(sim) / sd(obs)` and
#' `beta = mean(sim) / mean(obs)` (Gupta et al., 2009). `NSE` and `KGE` are
#' `NaN` if `obs` or `sim` has zero variance.
#'
#' @references
#' Gupta, H.V., Kling, H., Yilmaz, K.K., Martinez, G.F. (2009). Decomposition
#' of the mean squared error and NSE performance criteria: Implications for
#' improving hydrological modelling. *Journal of Hydrology*, 377, 80-91.
#'
#' @examples
#' obs <- c(1, 2, 3, 4, 5)
#' sim <- c(1.1, 1.9, 3.2, 4.1, 4.8)
#' gof_metrics(sim, obs)
#'
#' @importFrom stats complete.cases cor sd
#' @export
gof_metrics <- function(sim, obs) {
  stopifnot(length(sim) == length(obs))
  ok  <- stats::complete.cases(sim, obs)
  sim <- sim[ok]
  obs <- obs[ok]
  n   <- length(obs)

  if (n < 2L) {
    return(c(n_eval = n, RMSE = NA_real_, MAE = NA_real_, Bias = NA_real_,
             PBIAS = NA_real_, NSE = NA_real_, KGE = NA_real_, 
            KGE_alpha = NA_real_, KGE_beta = NA_real_))
  }

  err   <- sim - obs
  rmse  <- sqrt(mean(err^2))
  mae   <- mean(abs(err))
  bias  <- mean(err)
  pbias <- 100 * sum(err) / sum(obs)
  nse   <- 1 - sum(err^2) / sum((obs - mean(obs))^2)

  r     <- suppressWarnings(stats::cor(sim, obs))
  alpha <- stats::sd(sim) / stats::sd(obs)
  beta  <- mean(sim) / mean(obs)
  kge   <- 1 - sqrt((r - 1)^2 + (alpha - 1)^2 + (beta - 1)^2)

  c(n_eval = n, RMSE = rmse, MAE = mae, Bias = bias,
    PBIAS = pbias, NSE = nse, KGE = kge, KGE_alpha = alpha, KGE_beta= beta)
}

# time-weighted mean of the available samples per window, plus the sample count
window_mean <- function(data, time_col, value_col, by = "day") {
  miss <- setdiff(c(time_col, value_col), names(data))
  if (length(miss)) stop("Column(s) not found: ", paste(miss, collapse = ", "),
                         ". Available: ", paste(names(data), collapse = ", "), call. = FALSE)
  tm <- data[[time_col]]; x <- data[[value_col]]
  if (!inherits(tm, c("POSIXct", "Date")))
    stop("`", time_col, "` must be POSIXct or Date (use as.POSIXct()).", call. = FALSE)
  ok <- !is.na(x) & !is.na(tm)
  tm <- tm[ok]; x <- x[ok]
  o <- order(tm); tm <- tm[o]; x <- x[o]
  t <- as.numeric(tm)
  w <- (c(diff(t), 0) + c(0, diff(t))) / 2                 # time each sample represents
  g <- cut(tm, by)
  data.frame(window = levels(g),
             mean   = as.numeric(tapply(w * x, g, sum) / tapply(w, g, sum)),
             n      = as.integer(tapply(x, g, length)))
}


###
#' C-Q relationship: Fill the gaps in y from a log-log rating curve against flow q
#' Fill concentration gaps from a log-log concentration-discharge rating curve
#'
#' Fits `log(C) ~ log(Q)` to the sampled values of a concentration series and
#' uses the fitted curve to fill missing values from (complete) discharge.
#' Sampled values are kept unchanged; only gaps are filled. The
#' back-transformation from log space uses Duan's smearing correction.
#'
#' With `weighted = TRUE`, each sample is weighted by 1 / (number of samples
#' that day), so every sampling day contributes equally to the fit. This
#' limits the influence of clustered high-frequency (e.g. event-triggered)
#' samples on the rating curve. With `weighted = FALSE`, all samples count
#' equally (ordinary least squares, as in LOADEST-type rating curves).
#'
#' @param y Numeric vector of concentrations, `NA` where not sampled.
#'   Values `<= 0` are excluded from the fit.
#' @param q Numeric vector of discharge, same length as `y`. Should be
#'   gap-free; rows with `NA` or `<= 0` discharge are not filled.
#' @param t Date-time (POSIXct) or Date vector, same length as `y`. Only used
#'   when `weighted = TRUE`, to group samples by day.
#' @param rule Integer, 1 or 2, as in [stats::approx()]. `1` leaves `NA`
#'   before the first and after the last sample; `2` fills the whole series.
#' @param weighted Logical. If `TRUE`, weight samples so each
#'   sampling day counts once; if `FALSE` (default), weight all samples equally.
#'
#' @return Numeric vector the same length as `y`: observed values where
#'   available, rating-curve estimates elsewhere. Returns `y` unchanged if
#'   fewer than 3 valid samples are available.
#'
#' @references
#' Duan, N. (1983). Smearing estimate: a nonparametric retransformation
#'   method. *Journal of the American Statistical Association*, 78(383),
#'   605–610. \doi{10.1080/01621459.1983.10478017}
#'
#' Runkel, R. L., Crawford, C. G., & Cohn, T. A. (2004). Load Estimator
#'   (LOADEST): a FORTRAN program for estimating constituent loads in streams
#'   and rivers. USGS Techniques and Methods 4-A5. \doi{10.3133/tm4A5}
#'
#' @seealso [interp_col()] for linear interpolation in time.
#'
#' @examples
#' # Unweighted (conventional) rating curve
#' # df$conc_filled <- rc_col(df$conc, df$flow, weighted = FALSE)
#'
#' # Day-weighted rating curve
#' # df$conc_filled <- rc_col(df$conc, df$flow, df$`Date / time`, weighted = TRUE)
#'
#' @export
rc_col <- function(y, q, t = NULL, rule = 1, weighted = FALSE) {
  stopifnot(length(y) == length(q), rule %in% c(1, 2))
  if (weighted && is.null(t)) stop("`t` is required when `weighted = TRUE`.")

  ok <- !is.na(y) & !is.na(q) & y > 0 & q > 0
  if (sum(ok) < 3L) return(y)

  w <- if (weighted) 1 / stats::ave(rep(1, sum(ok)), as.Date(t[ok]), FUN = sum)
       else rep(1, sum(ok))

  ly <- log(y[ok]); lq <- log(q[ok])
  fit   <- stats::lm(ly ~ lq, weights = w)
  smear <- stats::weighted.mean(exp(stats::residuals(fit)), w)

  pred <- rep(NA_real_, length(y))
  okq  <- !is.na(q) & q > 0
  pred[okq] <- exp(stats::coef(fit)[1] + stats::coef(fit)[2] * log(q[okq])) * smear

  if (rule == 1) {
    rng <- range(which(ok))
    pred[-(rng[1]:rng[2])] <- NA_real_
  }
  dplyr::coalesce(y, pred)
}
