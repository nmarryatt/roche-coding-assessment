# Question 1 | SDTM Disposition (DS)
# Last Updated: 14/12/2026
# Author: Natalie Marryatt
# Run from the repository root with Rscript question_1_sdtm/01_create_ds_domain.R

## Set Up Data ======
suppressPackageStartupMessages(library(dplyr))
suppressPackageStartupMessages(library(tidyr))

ds_raw <- pharmaverseraw::ds_raw

study_ct <- sdtm.oak::read_ct_spec("references/study_ct.csv")

# OAK keys link mappings to the source row
ds_source <- ds_raw %>%
  sdtm.oak::generate_oak_id_vars(pat_var = "PATNUM", raw_src = "ds_raw")
oak_keys <- sdtm.oak::oak_id_vars()

## Map the Disposition Topic ======
# Use OTHERSP when present.
ds_source <- ds_source %>%
  mutate(reported_term = coalesce(OTHERSP, IT.DSTERM))

# map to DSTERM
ds <- sdtm.oak::assign_no_ct(
  raw_dat = ds_source,
  raw_var = "reported_term",
  tgt_var = "DSTERM"
)

## Derive Subject Identifiers ======
source_fields <- ds_source %>%
  select(
    all_of(oak_keys),
    STUDYID = STUDY,
    PATNUM,
    IT.DSDECOD,
    OTHERSP,
    INSTANCE
  )

ds <- ds %>%
  left_join(source_fields, by = oak_keys, relationship = "one-to-one") %>%
  mutate(
    # Extract the two-digit study suffix, e.g. CDISCPILOT01 -> 01
    USUBJID = paste(sub("^CDISCPILOT", "", STUDYID), PATNUM, sep = "-"),
    DOMAIN = "DS"
  )

## Map Disposition Term and Category ======
disposition_terms <- study_ct %>%
  filter(codelist_code == "C66727")

# Match collected labels and standard terms.
disposition_lookup <- bind_rows(
  disposition_terms %>% transmute(reason_key = collected_value, standard_term = term_value),
  disposition_terms %>% transmute(reason_key = term_value, standard_term = term_value)
) %>%
  mutate(reason_key = toupper(trimws(reason_key))) %>%
  distinct()

# Map Other events and randomisation outside C66727.
ds <- ds %>%
  mutate(reason_key = toupper(trimws(IT.DSDECOD))) %>%
  left_join(disposition_lookup, by = "reason_key", relationship = "many-to-one") %>%
  mutate(
    DSDECOD = case_when(
      !is.na(OTHERSP) ~ OTHERSP,
      IT.DSDECOD == "Randomized" ~ "RANDOMIZED",
      TRUE ~ standard_term
    ),
    DSCAT = case_when(
      !is.na(OTHERSP) ~ "OTHER EVENT",
      IT.DSDECOD == "Randomized" ~ "PROTOCOL MILESTONE",
      TRUE ~ "DISPOSITION EVENT"
    )
  ) %>%
  select(-reason_key, -standard_term)

## Map Visit Name and Number ======
# get visit number mapping
visit_numbers <- study_ct %>%
  filter(codelist_code == "VISITNUM") %>%
  transmute(visit_key = toupper(trimws(collected_value)), VISITNUM = as.numeric(term_value))

# get visit name mappings
visit_names <- study_ct %>%
  filter(codelist_code == "VISIT") %>%
  transmute(visit_key = toupper(trimws(collected_value)), VISIT = term_value)

# Capture fractional visit numbers from unscheduled visit labels 
unscheduled_pattern <- "^UNSCHEDULED\\s+([0-9]+\\.[0-9]+)$"

# Add visit number and names to ds
ds <- ds %>%
  mutate(visit_key = toupper(trimws(INSTANCE))) %>%
  left_join(visit_numbers, by = "visit_key", relationship = "many-to-one") %>%
  left_join(visit_names, by = "visit_key", relationship = "many-to-one") %>%
  mutate(
    # Extract visit numbers from unscheduled labels
    unscheduled_number = as.numeric(
      stringr::str_match(visit_key, unscheduled_pattern)[, 2]
    ),
    
    # Prioritise study CT mappings
    VISITNUM = coalesce(VISITNUM, unscheduled_number),
    VISIT = coalesce(
      VISIT,
      if_else(!is.na(unscheduled_number), visit_key, NA_character_)
    )
  ) %>%
  select(-visit_key, -unscheduled_number)

## Map Collection and Event Dates ======
# Keep date-only values when collection time is missing
ds <- ds %>%
  # derive DSDTC from DSDTCOL and DSTMCOL
  sdtm.oak::assign_datetime(
    raw_dat = ds_source,
    raw_var = c("DSDTCOL", "DSTMCOL"),
    raw_fmt = c("mm-dd-yyyy", "H:M"),
    tgt_var = "DSDTC"
  ) %>%
  # derive DSSTDTC from IT.DSSTDAT
  sdtm.oak::assign_datetime(
    raw_dat = ds_source,
    raw_var = "IT.DSSTDAT",
    raw_fmt = "mm-dd-yyyy",
    tgt_var = "DSSTDTC"
  )

## Derive Study Day and Sequence ======
# Use randomisation as a proxy for the reference start date (RFSTDTC).
# Independently validated against DM.RFSTDTC, with all available
# randomisation dates matching the corresponding reference dates.
# Retain missing DSSTDY for participants without a reference date.

ds <- ds %>%
  mutate(across(c(DSDTC, DSSTDTC), as.character), event_date = as.Date(DSSTDTC))

randomisation_dates <- ds %>%
  filter(IT.DSDECOD == "Randomized", !is.na(event_date)) %>%
  distinct(STUDYID, USUBJID, reference_date = event_date)

# Dates before randomisation use negative days. Screen failures have no reference date
ds <- ds %>%
  left_join(randomisation_dates, by = c("STUDYID", "USUBJID"), relationship = "many-to-one") %>%
  mutate(
    days_from_reference = as.integer(event_date - reference_date),
    DSSTDY = days_from_reference + as.integer(days_from_reference >= 0L)
  ) %>%
  # Source row order breaks same-day ties.
  sdtm.oak::derive_seq(
    tgt_var = "DSSEQ",
    rec_vars = c("STUDYID", "USUBJID", "event_date", "oak_id"),
    sbj_vars = c("STUDYID", "USUBJID")
  ) %>%
  select(-event_date, -reference_date, -days_from_reference)

## Select and Export Final DS ======
ds_clean <- ds %>%
  select(
    STUDYID, DOMAIN, USUBJID, DSSEQ, DSTERM, DSDECOD, DSCAT,
    VISITNUM, VISIT, DSDTC, DSSTDTC, DSSTDY
  )

# Confirm record integrity before export
stopifnot(
  "Unexpected change in record count" =
    nrow(ds_clean) == nrow(ds_raw),
  "Duplicate disposition records" =
    !anyDuplicated(ds_clean[c("STUDYID", "USUBJID", "DSSEQ")])
)

output_path <- "question_1_sdtm/ds.csv"
write.csv(ds_clean, output_path, row.names = FALSE, na = "")

cat(
  "Created", output_path, "with",
  nrow(ds_clean), "records and", ncol(ds_clean), "variables for",
  n_distinct(ds_clean$USUBJID), "participants.\n"
)
cat(sprintf("Records with missing DSSTDY: %d\n", sum(is.na(ds_clean$DSSTDY))))

if (interactive()) {
  View(ds_clean)
}

## Run Submission Checks ======
# Run tests when invoked with Rscript.
if (sys.nframe() == 0L) {
  source("question_1_sdtm/tests/run_tests.R")
  run_ds_tests(environment())
}
