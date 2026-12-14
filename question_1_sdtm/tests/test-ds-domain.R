# The runner builds DS and provides the working data and final export.
raw_in_ds_order <- ds_raw[ds$oak_id, ]

test_that("DS contains the requested columns with SDTMIG types", {
  expected_columns <- c(
    "STUDYID", "DOMAIN", "USUBJID", "DSSEQ", "DSTERM", "DSDECOD", "DSCAT",
    "VISITNUM", "VISIT", "DSDTC", "DSSTDTC", "DSSTDY"
  )
  numeric_columns <- c("DSSEQ", "VISITNUM", "DSSTDY")
  character_columns <- setdiff(expected_columns, numeric_columns)

  expect_named(ds_clean, expected_columns)
  expect_true(all(vapply(ds_clean[numeric_columns], is.numeric, logical(1))))
  expect_true(all(vapply(ds_clean[character_columns], is.character, logical(1))))
  expect_true(all(ds_clean$DOMAIN == "DS"))
  expect_false(anyNA(ds_clean[setdiff(expected_columns, "DSSTDY")]))
  # CSV preserves values and column names, but cannot store R variable labels.
  expect_equal(lapply(ds_export, as.vector), lapply(ds_clean, as.vector))
})

test_that("participant records are preserved and numbered in chronological order", {
  expect_equal(nrow(ds_clean), nrow(ds_raw))
  expect_equal(sort(ds$oak_id), seq_len(nrow(ds_raw)))
  expect_equal(ds_clean$STUDYID, raw_in_ds_order$STUDY)
  study_suffix <- substr(raw_in_ds_order$STUDY, nchar(raw_in_ds_order$STUDY) - 1L, nchar(raw_in_ds_order$STUDY))
  expect_equal(ds_clean$USUBJID, paste(study_suffix, raw_in_ds_order$PATNUM, sep = "-"))
  expect_equal(length(unique(ds_clean$USUBJID)), 306L)
  expect_equal(anyDuplicated(ds_clean[c("STUDYID", "USUBJID", "DSSEQ")]), 0L)

  ordered <- ds[order(ds$STUDYID, ds$USUBJID, ds$DSSTDTC, ds$oak_id), ]
  ids <- interaction(ordered$STUDYID, ordered$USUBJID, drop = TRUE)
  expect_equal(ordered$DSSEQ, ave(ordered$DSSEQ, ids, FUN = seq_along))
})

test_that("reported terms, standard terms and categories follow the form rules", {
  other <- !is.na(raw_in_ds_order$OTHERSP)
  randomised <- which(!other & raw_in_ds_order$IT.DSDECOD == "Randomized")
  disposition <- setdiff(which(!other), randomised)
  detailed_term <- which(raw_in_ds_order$IT.DSTERM == "Lack of Efficacy, Patient Caregiver Perception")
  completed <- which(!other & raw_in_ds_order$IT.DSDECOD == "Completed")

  expect_equal(ds_clean$DSTERM[other], raw_in_ds_order$OTHERSP[other])
  expect_equal(ds_clean$DSTERM[!other], raw_in_ds_order$IT.DSTERM[!other])
  expect_equal(ds_clean$DSDECOD[other], raw_in_ds_order$OTHERSP[other])
  expect_true(all(ds_clean$DSDECOD[randomised] == "RANDOMIZED"))
  expect_true(all(ds_clean$DSDECOD[disposition] %in% disposition_terms$term_value))
  expect_gt(length(detailed_term), 0)
  expect_true(all(ds_clean$DSDECOD[detailed_term] == "LACK OF EFFICACY"))
  expect_gt(length(completed), 0)
  expect_true(all(ds_clean$DSDECOD[completed] == "COMPLETED"))
  expect_true(all(ds_clean$DSCAT[other] == "OTHER EVENT"))
  expect_true(all(ds_clean$DSCAT[randomised] == "PROTOCOL MILESTONE"))
  expect_true(all(ds_clean$DSCAT[disposition] == "DISPOSITION EVENT"))
})

test_that("visits use study terminology or the fractional number in the raw label", {
  numbers <- subset(study_ct, codelist_code == "VISITNUM")
  visit_labels <- subset(study_ct, codelist_code == "VISIT")
  raw_labels <- trimws(raw_in_ds_order$INSTANCE)
  raw_keys <- toupper(raw_labels)
  number_index <- match(raw_keys, toupper(trimws(numbers$collected_value)))
  name_index <- match(raw_keys, toupper(trimws(visit_labels$collected_value)))
  lookup_numbers <- as.numeric(numbers$term_value[number_index])
  lookup_names <- visit_labels$term_value[name_index]
  fallback <- is.na(lookup_numbers) | is.na(lookup_names)
  fallback_values <- grep("^Unscheduled [0-9]+[.][0-9]+$", raw_labels, value = TRUE)

  expect_equal(ds_clean$VISITNUM[!fallback], lookup_numbers[!fallback])
  expect_equal(ds_clean$VISIT[!fallback], lookup_names[!fallback])
  expect_equal(raw_labels[fallback], fallback_values)
  expect_length(fallback_values, 8L)
  expect_equal(ds_clean$VISITNUM[fallback], as.numeric(sub("Unscheduled ", "", fallback_values)))
  expect_equal(ds_clean$VISIT[fallback], toupper(fallback_values))
})

test_that("ISO 8601 dates preserve the source dates and collection time precision", {
  event_date <- format(as.Date(raw_in_ds_order$IT.DSSTDAT, "%m-%d-%Y"), "%Y-%m-%d")
  collection_date <- format(as.Date(raw_in_ds_order$DSDTCOL, "%m-%d-%Y"), "%Y-%m-%d")
  has_time <- !is.na(raw_in_ds_order$DSTMCOL)
  expected_collection <- collection_date
  expected_collection[has_time] <- paste0(
    collection_date[has_time], "T", raw_in_ds_order$DSTMCOL[has_time]
  )

  expect_equal(ds_clean$DSSTDTC, event_date)
  expect_equal(ds_clean$DSDTC, expected_collection)
  expect_equal(sum(event_date != collection_date), 1L)
})

test_that("study days use raw randomisation dates and skip day zero", {
  randomised <- which(raw_in_ds_order$IT.DSDECOD == "Randomized")
  screen_failures <- which(raw_in_ds_order$IT.DSDECOD == "Screen Failure")
  raw_ids <- paste(raw_in_ds_order$STUDY, raw_in_ds_order$PATNUM, sep = "-")
  raw_dates <- as.Date(raw_in_ds_order$IT.DSSTDAT, "%m-%d-%Y")
  reference <- raw_dates[randomised][match(raw_ids, raw_ids[randomised])]
  days_from_reference <- as.integer(raw_dates - reference)
  expected_day <- ifelse(days_from_reference < 0L, days_from_reference, days_from_reference + 1L)

  expect_equal(ds_clean$DSSTDY, expected_day)
  expect_length(screen_failures, 52L)
  expect_identical(which(is.na(ds_clean$DSSTDY)), screen_failures)
  expect_equal(sum(ds_clean$DSSTDY < 0L, na.rm = TRUE), 7L)
  expect_false(any(ds_clean$DSSTDY == 0L, na.rm = TRUE))
  expect_length(randomised, 254L)
  expect_true(all(ds_clean$DSSTDY[randomised] == 1L))
})
