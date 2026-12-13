# Use base R to calculate the expected dates from complete SDTM strings.
subject_date <- function(usubjid, dtc, subjects, fun) {
  complete <- !is.na(dtc) & grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}($|T)", dtc)
  dates <- as.Date(substr(dtc[complete], 1L, 10L), format = "%Y-%m-%d")
  summaries <- tapply(as.numeric(dates), usubjid[complete], fun)
  # Match ADSL order and retain missing dates for participants without a match.
  as.Date(as.numeric(summaries[subjects]), origin = "1970-01-01")
}

# The packaged zero-dose placebo records use the label "PLACEBO".
eligible_ex <- ex[which(ex$EXDOSE > 0 | (ex$EXDOSE == 0 & ex$EXTRT == "PLACEBO")), ]
subjects <- adsl_clean$USUBJID

test_that("ADSL has one row per DM participant and the expected column types", {
  expected_columns <- c(
    "STUDYID", "USUBJID", "SUBJID", "SITEID", "AGE", "AGEU", "AGEGR9", "AGEGR9N",
    "SEX", "RACE", "ETHNIC", "ARMCD", "ARM", "ACTARMCD", "ACTARM", "ITTFL",
    "TRTSDTM", "TRTSTMF", "TRTEDTM", "TRTETMF", "LSTAVLDT"
  )
  character_columns <- setdiff(expected_columns, c("AGE", "AGEGR9N", "TRTSDTM", "TRTEDTM", "LSTAVLDT"))

  # Compare the schema and DM participant IDs before checking R column types.
  expect_named(adsl_clean, expected_columns)
  expect_equal(nrow(adsl_clean), 306L)
  expect_equal(anyDuplicated(adsl_clean[c("STUDYID", "USUBJID")]), 0L)
  expect_identical(adsl_clean$USUBJID, dm$USUBJID)
  expect_true(all(vapply(adsl_clean[character_columns], is.character, logical(1))))
  expect_true(is.numeric(adsl_clean$AGE))
  expect_type(adsl_clean$AGEGR9N, "integer")
  expect_s3_class(adsl_clean$TRTSDTM, "POSIXct")
  expect_s3_class(adsl_clean$TRTEDTM, "POSIXct")
  expect_s3_class(adsl_clean$LSTAVLDT, "Date")
})

test_that("age group labels and codes match the age boundaries", {
  # Check both cutoffs and missing age with examples, then check all DM ages.
  examples <- admiral::derive_vars_cat(
    data.frame(AGE = c(17, 18, 50, 51, NA_real_)),
    definition = age_group_definition
  )
  expect_equal(examples$AGEGR9, c("<18", "18 - 50", "18 - 50", ">50", NA_character_))
  expect_equal(examples$AGEGR9N, c(1L, 2L, 2L, 3L, NA_integer_))

  expected_groups <- ifelse(dm$AGE < 18, "<18", ifelse(dm$AGE <= 50, "18 - 50", ">50"))
  expect_equal(adsl_clean$AGEGR9, expected_groups)
  expect_equal(adsl_clean$AGEGR9N, match(expected_groups, c("<18", "18 - 50", ">50")))
})

test_that("ITTFL follows the specified rule for populated ARM", {
  # Screen failures have a populated ARM in this data and must receive Y.
  arm_populated <- !is.na(dm$ARM) & nzchar(trimws(dm$ARM))
  screen_failures <- which(dm$ARM == "Screen Failure")

  expect_equal(adsl_clean$ITTFL, ifelse(arm_populated, "Y", "N"))
  expect_length(screen_failures, 52L)
  expect_true(all(adsl_clean$ITTFL[screen_failures] == "Y"))
})

test_that("exposure preparation filters doses and handles partial times", {
  # Rows 1-4 cover date-only through full timestamps. Row 5 has partial dates.
  # Rows 6-8 test exclusion of zero non-placebo, negative, and missing doses.
  examples <- data.frame(
    EXSEQ = 1:8,
    EXDOSE = c(0, 1, 1, 1, 1, 0, -1, NA_real_),
    EXTRT = c("STUDY PLACEBO", rep("DRUG", 7)),
    EXSTDTC = c(
      "2024-01-02", "2024-01-02T09", "2024-01-02T09:30", "2024-01-02T09:30:15",
      "2024-01", rep("2024-01-02", 3)
    ),
    EXENDTC = c(
      "2024-01-03", "2024-01-03T09", "2024-01-03T09:30", "2024-01-03T09:30:15",
      "2024", rep("2024-01-03", 3)
    )
  )
  result <- prepare_exposure_dates(examples)

  expect_equal(result$EXSEQ, 1:5)
  expect_equal(
    format(result$TRTSDTM, "%Y-%m-%dT%H:%M:%S", tz = "UTC"),
    c("2024-01-02T00:00:00", "2024-01-02T09:00:00", "2024-01-02T09:30:00",
      "2024-01-02T09:30:15", NA_character_)
  )
  # The start flag is blank when only seconds were imputed.
  expect_equal(result$TRTSTMF, c("H", "M", NA_character_, NA_character_, NA_character_))
  expect_equal(
    format(result$TRTEDTM, "%Y-%m-%dT%H:%M:%S", tz = "UTC"),
    c("2024-01-03T23:59:59", "2024-01-03T09:59:59", "2024-01-03T09:30:59",
      "2024-01-03T09:30:15", NA_character_)
  )
  expect_equal(result$TRTETMF, c("H", "M", "S", NA_character_, NA_character_))
})

test_that("treatment dates use the first qualifying start and last qualifying end", {
  # Compare against the minimum EX start date and maximum EX end date per participant.
  expected_start <- subject_date(eligible_ex$USUBJID, eligible_ex$EXSTDTC, subjects, min)
  expected_end <- subject_date(eligible_ex$USUBJID, eligible_ex$EXENDTC, subjects, max)
  has_start <- !is.na(expected_start)
  has_end <- !is.na(expected_end)

  expect_equal(as.Date(adsl_clean$TRTSDTM, tz = "UTC"), expected_start)
  expect_equal(as.Date(adsl_clean$TRTEDTM, tz = "UTC"), expected_end)
  expect_equal(sum(has_start), 254L)
  expect_equal(sum(has_end), 252L)
  # All populated dates in the supplied EX lack clock times.
  expect_equal(adsl_clean$TRTSTMF, ifelse(has_start, "H", NA_character_))
  expect_equal(adsl_clean$TRTETMF, ifelse(has_end, "H", NA_character_))
  expect_true(all(format(adsl_clean$TRTSDTM[has_start], "%T", tz = "UTC") == "00:00:00"))
  expect_true(all(format(adsl_clean$TRTEDTM[has_end], "%T", tz = "UTC") == "23:59:59"))
})

test_that("last known alive is the latest complete date from the four sources", {
  # Require a VS result, then compare the latest eligible date from each source.
  has_vs_result <- !is.na(vs$VSSTRESN) | nzchar(trimws(vs$VSSTRESC), keepNA = TRUE)
  valid_vs <- vs[which(has_vs_result), ]
  expected <- pmax(
    subject_date(valid_vs$USUBJID, valid_vs$VSDTC, subjects, max),
    subject_date(ae$USUBJID, ae$AESTDTC, subjects, max),
    subject_date(ds$USUBJID, ds$DSSTDTC, subjects, max),
    subject_date(eligible_ex$USUBJID, eligible_ex$EXENDTC, subjects, max),
    na.rm = TRUE
  )

  expect_equal(adsl_clean$LSTAVLDT, expected)
  # Every participant has at least one complete disposition date.
  expect_false(anyNA(adsl_clean$LSTAVLDT))
})

test_that("the CSV preserves ADSL values and full timestamps", {
  # Compare exported text, including the seconds at midnight.
  expected_csv <- lapply(adsl_clean, as.character)
  expected_csv$TRTSDTM <- format(adsl_clean$TRTSDTM, "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  expected_csv$TRTEDTM <- format(adsl_clean$TRTEDTM, "%Y-%m-%dT%H:%M:%S", tz = "UTC")

  expect_equal(nrow(adsl_export), nrow(adsl_clean))
  expect_identical(as.list(adsl_export), expected_csv)
})
