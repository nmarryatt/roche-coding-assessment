adae_source <- pharmaverseadam::adae
adsl_source <- pharmaverseadam::adsl
subject_key <- c("STUDYID", "USUBJID")
safety_source <- subset(adsl_source, SAFFL == "Y")

test_that("the TEAE HTML presents the correct participant counts and percentages", {
  # Count unique participants independently for each rendered row and arm.
  safety_teae <- merge(
    subset(adae_source, SAFFL == "Y" & TRTEMFL == "Y"),
    safety_source[c(subject_key, "ACTARM")],
    by = c(subject_key, "ACTARM")
  )
  arm_sizes <- table(safety_source$ACTARM)
  denominators <- c(arm_sizes, Total = nrow(safety_source))

  html <- xml2::read_html(file.path(report_dir, "ae_summary_table.html"))
  headers <- xml2::xml_find_all(html, ".//thead/tr[th[@id='label']]/th[position() > 1]")
  expect_identical(xml2::xml_text(xml2::xml_find_first(headers, ".//strong")), names(denominators))
  header_sizes <- sub(".*N = ([0-9]+)$", "\\1", xml2::xml_text(xml2::xml_find_first(headers, "./span")))
  expect_equal(as.integer(header_sizes), as.integer(denominators))

  rows <- xml2::xml_find_all(html, ".//tbody/tr")
  labels <- xml2::xml_text(xml2::xml_find_first(rows, "./td[@headers='label']"))
  is_term <- startsWith(labels, "\u00a0")
  labels <- sub("^\u00a0+", "", labels)
  is_class <- !is_term & seq_along(labels) > 1L
  # Every indented term belongs to the preceding system organ class.
  parent_row <- cummax(ifelse(is_class, seq_along(labels), 1L))
  parent_class <- labels[parent_row]

  expect_identical(labels[1], "Treatment Emergent AEs")
  expect_setequal(labels[is_class], unique(safety_teae$AESOC))
  rendered_pairs <- paste(parent_class[is_term], labels[is_term], sep = "|")
  expect_setequal(rendered_pairs, unique(paste(safety_teae$AESOC, safety_teae$AETERM, sep = "|")))
  expect_equal(anyDuplicated(labels[is_class]), 0L)
  expect_equal(anyDuplicated(rendered_pairs), 0L)

  expected_counts <- vapply(seq_along(rows), function(i) {
    events <- safety_teae
    if (i > 1L) {
      events <- events[events$AESOC == parent_class[i], ]
    }
    if (is_term[i]) {
      events <- events[events$AETERM == labels[i], ]
    }
    people <- unique(events[c(subject_key, "ACTARM")])
    c(vapply(names(arm_sizes), function(arm) sum(people$ACTARM == arm), integer(1)), nrow(people))
  }, numeric(length(denominators)))
  expected_cells <- sprintf(
    "%d (%.1f%%)", expected_counts, 100 * sweep(expected_counts, 1L, denominators, "/")
  )
  actual_cells <- xml2::xml_text(xml2::xml_find_all(rows, "./td[position() > 1]"))
  expect_identical(actual_cells, expected_cells)

  total_counts <- expected_counts[nrow(expected_counts), ]
  expect_true(all(diff(total_counts[is_class]) <= 0))
  term_counts <- split(total_counts[is_term], parent_class[is_term])
  expect_true(all(vapply(term_counts, function(counts) all(diff(counts) <= 0), logical(1))))
})

test_that("the severity plot presents all safety AE records by treatment and severity", {
  safety_events <- subset(adae_source, SAFFL == "Y")
  severity_order <- c("MILD", "MODERATE", "SEVERE")
  expected <- table(safety_events$ACTARM, factor(safety_events$AESEV, levels = severity_order))
  shown <- severity_distribution
  row_index <- match(shown$ACTARM, rownames(expected))
  col_index <- match(as.character(shown$AESEV), colnames(expected))

  expect_equal(nrow(shown), length(expected))
  expect_equal(anyDuplicated(shown[c("ACTARM", "AESEV")]), 0L)
  expect_equal(shown$event_count, expected[cbind(row_index, col_index)])
  expect_equal(shown$arm_event_total, unname(rowSums(expected)[row_index]))
  expect_equal(shown$percent, 100 * prop.table(expected, margin = 1)[cbind(row_index, col_index)])

  built <- ggplot2::ggplot_build(severity_plot)
  bars <- built$data[[1]]
  segments <- cbind(as.integer(bars$x), bars$group)
  expect_equal(nrow(bars), length(expected))
  expect_equal(anyDuplicated(segments), 0L)
  expect_equal(bars$ymax - bars$ymin, expected[segments])
  expect_identical(
    as.character(built$layout$panel_params[[1]]$x$get_labels()),
    sprintf("%s (n = %d)", rownames(expected), rowSums(expected))
  )
  # The short severe segments have their own label layer.
  labels <- built$data[[2]]
  labels <- labels[nzchar(labels$label), ]
  severe_labels <- built$data[[3]]
  expect_equal(
    as.integer(labels$label),
    expected[cbind(as.integer(labels$x), labels$group)]
  )
  expect_equal(as.integer(severe_labels$label), unname(expected[round(severe_labels$x), "SEVERE"]))
  expect_equal(nrow(labels) + nrow(severe_labels), sum(expected > 0L))
})

test_that("the top 10 plot presents ranked participant incidence and exact intervals", {
  # Use a base R cross-tabulation of unique participant-term pairs.
  events <- merge(adae_source, safety_source[subject_key], by = subject_key)
  pairs <- unique(events[!is.na(events$AETERM) & nzchar(trimws(events$AETERM)), c(subject_key, "AETERM")])
  frequencies <- table(pairs$AETERM)
  ranked <- head(order(-as.integer(frequencies), names(frequencies), method = "radix"), 10)
  counts <- as.integer(frequencies[ranked])
  denominator <- nrow(safety_source)
  expected_lower <- stats::qbeta(0.025, counts, denominator - counts + 1)
  expected_upper <- stats::qbeta(0.975, counts + 1, denominator - counts)

  expect_equal(safety_n, denominator)
  expect_identical(as.character(top_ae_incidence$AETERM), names(frequencies)[ranked])
  expect_equal(top_ae_incidence$participants, counts)
  expect_equal(top_ae_incidence$incidence, counts / denominator)
  expect_equal(top_ae_incidence$lower, expected_lower)
  expect_equal(top_ae_incidence$upper, expected_upper)

  built <- ggplot2::ggplot_build(top_ae_plot)
  expect_identical(rev(built$layout$panel_params[[1]]$y$get_labels()), names(frequencies)[ranked])
  expect_equal(built$data[[2]]$x, counts / denominator)
  expect_equal(built$data[[1]]$xmin, expected_lower)
  expect_equal(built$data[[1]]$xmax, expected_upper)
  expect_match(ggplot2::get_labs(top_ae_plot)$subtitle, sprintf("n = %d", denominator), fixed = TRUE)
})

test_that("both plots export as PNG files", {
  png_signature <- as.raw(c(137, 80, 78, 71, 13, 10, 26, 10))
  for (file in c("ae_severity_distribution.png", "top_10_ae_incidence.png")) {
    expect_identical(readBin(file.path(report_dir, file), "raw", n = 8L), png_signature)
  }
})
