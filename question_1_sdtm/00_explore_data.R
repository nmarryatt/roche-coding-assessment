# Exploratory analysis for Question 1 | SDTM Disposition (DS)
# Date: 13/12/2026
# Author: Natalie Marryatt
# Run from the repository root.
suppressPackageStartupMessages(library(dplyr))

## Explore Raw Disposition Data ======
ds_raw <- pharmaverseraw::ds_raw
glimpse(ds_raw)
cat("Participants:", n_distinct(ds_raw$STUDY, ds_raw$PATNUM), "\n")

cat("\nMissing values by column\n")
print(colSums(is.na(ds_raw)))

cat("\nRecords by visit\n")
print(count(ds_raw, INSTANCE, sort = TRUE), n = Inf)

cat("\nRecords by disposition reason\n")
print(count(ds_raw, IT.DSDECOD, sort = TRUE), n = Inf)

## Cross-check Study Days Against Published DM ======
# Compare the exported study days with days calculated from DM.RFSTDTC.
dm_reference <- pharmaversesdtm::dm %>%
  transmute(STUDYID, USUBJID, RFSTDTC = na_if(trimws(RFSTDTC), ""), matched_in_dm = TRUE)

study_day_review <- read.csv("question_1_sdtm/ds.csv", na.strings = "") %>%
  as_tibble() %>%
  select(STUDYID, USUBJID, DSSEQ, DSDECOD, DSSTDTC, DSSTDY) %>%
  left_join(dm_reference, by = c("STUDYID", "USUBJID"), relationship = "many-to-one") %>%
  mutate(
    days_from_reference = as.integer(as.Date(DSSTDTC) - as.Date(RFSTDTC)),
    DSSTDY_DM = if_else(days_from_reference < 0L, days_from_reference, days_from_reference + 1L),
    days_match = coalesce(matched_in_dm, FALSE) &
      (coalesce(DSSTDY == DSSTDY_DM, FALSE) | (is.na(DSSTDY) & is.na(DSSTDY_DM)))
  ) %>%
  select(-days_from_reference)

cat("\nExported study days compared with DM\n")
study_day_review %>%
  summarise(
    records = n(),
    matching_days = sum(days_match & !is.na(DSSTDY)),
    both_missing = sum(days_match & is.na(DSSTDY)),
    unmatched_to_dm = sum(is.na(matched_in_dm)),
    disagreements = sum(!days_match & !is.na(matched_in_dm))
  ) %>%
  print(width = Inf)

cat("\nRandomisation dates compared with DM.RFSTDTC\n")
study_day_review %>%
  filter(DSDECOD == "RANDOMIZED") %>%
  count(dates_match = coalesce(DSSTDTC == RFSTDTC, FALSE), name = "participants") %>%
  print()
