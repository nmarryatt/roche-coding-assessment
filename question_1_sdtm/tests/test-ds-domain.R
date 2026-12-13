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

test_that("visit numbers preserve both planned and fractional unscheduled visits", {
  week_4 <- which(raw_in_ds_order$INSTANCE == "Week 4")
  unscheduled <- which(raw_in_ds_order$INSTANCE == "Unscheduled 8.2")

  expect_gt(length(week_4), 0)
  expect_true(all(ds_clean$VISITNUM[week_4] == 5))
  expect_true(all(ds_clean$VISIT[week_4] == "WEEK 4"))
  expect_gt(length(unscheduled), 0)
  expect_true(all(ds_clean$VISITNUM[unscheduled] == 8.2))
  expect_true(all(ds_clean$VISIT[unscheduled] == "UNSCHEDULED 8.2"))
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

test_that("study days use the DM reference date and skip day zero", {
  reference <- as.Date(dm$RFSTDTC[match(ds_clean$USUBJID, dm$USUBJID)])
  days_from_reference <- as.integer(as.Date(ds_clean$DSSTDTC) - reference)
  expected_day <- days_from_reference + as.integer(days_from_reference >= 0L)
  randomised <- which(raw_in_ds_order$IT.DSDECOD == "Randomized")

  expect_equal(ds_clean$DSSTDY, expected_day)
  expect_equal(sum(is.na(ds_clean$DSSTDY)), 52L)
  expect_false(any(ds_clean$DSSTDY == 0L, na.rm = TRUE))
  expect_length(randomised, 254L)
  expect_true(all(ds_clean$DSSTDY[randomised] == 1L))
})
