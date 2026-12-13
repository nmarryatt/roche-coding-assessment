# Question 1 | SDTM Disposition (DS)
# Run from the repository root with Rscript question_1_sdtm/01_create_ds_domain.R.

suppressPackageStartupMessages(library(dplyr))

# 1. Load the raw disposition records, study terminology and subject references.
ds_raw <- pharmaverseraw::ds_raw
study_ct <- sdtm.oak::read_ct_spec("references/study_ct.csv")
dm <- pharmaversesdtm::dm

# 2. Set the study, domain and subject identifiers.
# In this pilot study, the raw PATNUM matches SITEID-SUBJID in DM.
subject_ids <- dm %>%
  transmute(STUDYID, PATNUM = paste(SITEID, SUBJID, sep = "-"), USUBJID)

# OAK keys let later mappings attach values to the correct raw record.
ds <- ds_raw %>%
  sdtm.oak::generate_oak_id_vars(pat_var = "PATNUM", raw_src = "ds_raw") %>%
  rename(STUDYID = STUDY) %>%
  mutate(DOMAIN = "DS") %>%
  left_join(subject_ids, by = c("STUDYID", "PATNUM"), relationship = "many-to-one") %>%
  relocate(STUDYID, DOMAIN, USUBJID, PATNUM)

# 3. Number each participant's records from earliest to latest event date.
# Use the source row order for events recorded on the same date.
ds <- ds %>%
  mutate(event_date = as.Date(IT.DSSTDAT, format = "%m-%d-%Y")) %>%
  sdtm.oak::derive_seq(
    tgt_var = "DSSEQ",
    rec_vars = c("STUDYID", "USUBJID", "event_date", "oak_id"),
    sbj_vars = c("STUDYID", "USUBJID")
  ) %>%
  select(-event_date) %>%
  relocate(DSSEQ, .after = PATNUM)

# 4. Preserve the reported term, using the "Other, specify" text when present.
ds <- ds %>%
  mutate(DSTERM = coalesce(OTHERSP, IT.DSTERM)) %>%
  relocate(DSTERM, .after = DSSEQ)

# 5. Derive the standardised disposition term.
disposition_terms <- study_ct %>%
  filter(codelist_code == "C66727")

# The raw reason can match either the collected label or the standard term.
# For example, the lookup contains "Complete", but the raw data uses "Completed".
disposition_lookup <- bind_rows(
  disposition_terms %>% transmute(reason_key = collected_value, standard_term = term_value),
  disposition_terms %>% transmute(reason_key = term_value, standard_term = term_value)
) %>%
  mutate(reason_key = toupper(trimws(reason_key))) %>%
  distinct()

ds <- ds %>%
  mutate(reason_key = toupper(trimws(IT.DSDECOD))) %>%
  left_join(disposition_lookup, by = "reason_key", relationship = "many-to-one") %>%
  mutate(
    DSDECOD = case_when(
      !is.na(OTHERSP) ~ OTHERSP,
      IT.DSDECOD == "Randomized" ~ "RANDOMIZED",
      TRUE ~ standard_term
    )
  ) %>%
  select(-reason_key, -standard_term) %>%
  relocate(DSDECOD, .after = DSTERM)

# 6. Classify each event using the first matching form rule.
ds <- ds %>%
  mutate(
    DSCAT = case_when(
      !is.na(OTHERSP) ~ "OTHER EVENT",
      IT.DSDECOD == "Randomized" ~ "PROTOCOL MILESTONE",
      TRUE ~ "DISPOSITION EVENT"
    )
  ) %>%
  relocate(DSCAT, .after = DSDECOD)

# 7. Match the raw visit label to the study visit number and name.
visit_numbers <- study_ct %>%
  filter(codelist_code == "VISITNUM") %>%
  transmute(visit_key = toupper(trimws(collected_value)), VISITNUM = as.numeric(term_value))

visit_names <- study_ct %>%
  filter(codelist_code == "VISIT") %>%
  transmute(visit_key = toupper(trimws(collected_value)), VISIT = term_value)

ds <- ds %>%
  mutate(visit_key = toupper(trimws(INSTANCE))) %>%
  left_join(visit_numbers, by = "visit_key", relationship = "many-to-one") %>%
  left_join(visit_names, by = "visit_key", relationship = "many-to-one")

# Fill gaps using the published Subject Visits (SV) data for the same study.
# Use one name and number per study and label, even if many participants share it.
missing_visits <- ds %>%
  filter(is.na(VISITNUM) | is.na(VISIT)) %>%
  distinct(STUDYID, visit_key)

sv_visit_lookup <- pharmaversesdtm::sv %>%
  transmute(
    STUDYID,
    visit_key = toupper(trimws(VISIT)),
    sv_visitnum = VISITNUM,
    sv_visit = VISIT
  ) %>%
  semi_join(missing_visits, by = c("STUDYID", "visit_key")) %>%
  distinct()

ds <- ds %>%
  left_join(sv_visit_lookup, by = c("STUDYID", "visit_key"), relationship = "many-to-one") %>%
  mutate(
    VISITNUM = coalesce(VISITNUM, sv_visitnum),
    VISIT = coalesce(VISIT, sv_visit)
  ) %>%
  select(-visit_key, -sv_visitnum, -sv_visit) %>%
  relocate(VISITNUM, VISIT, .after = DSCAT)

# 8. Format the collection date/time and event date as ISO 8601 text.
# Build the date columns alongside the OAK keys, then attach them to DS.
ds_dates <- sdtm.oak::assign_datetime(
  tgt_var = "DSDTC",
  raw_dat = ds,
  raw_var = c("DSDTCOL", "DSTMCOL"),
  raw_fmt = c("mm-dd-yyyy", "H:M")
) %>%
  sdtm.oak::assign_datetime(
    tgt_var = "DSSTDTC",
    raw_dat = ds,
    raw_var = "IT.DSSTDAT",
    raw_fmt = "mm-dd-yyyy"
  ) %>%
  mutate(across(c(DSDTC, DSSTDTC), as.character))

ds <- ds %>%
  left_join(ds_dates, by = sdtm.oak::oak_id_vars(), relationship = "one-to-one") %>%
  relocate(DSDTC, DSSTDTC, .after = VISIT)

# 9. Calculate the event study day relative to each participant's RFSTDTC.
# The reference date is day 1. A missing reference date gives a missing study day.
ds <- ds %>%
  sdtm.oak::derive_study_day(
    dm_domain = dm,
    tgdt = "DSSTDTC",
    refdt = "RFSTDTC",
    study_day_var = "DSSTDY"
  ) %>%
  # derive_study_day converts the event date to Date during calculation.
  mutate(DSSTDTC = as.character(DSSTDTC))

# 10. Keep the 12 requested variables in assessment order and export the result.
ds_clean <- ds %>%
  select(
    STUDYID, DOMAIN, USUBJID, DSSEQ, DSTERM, DSDECOD, DSCAT,
    VISITNUM, VISIT, DSDTC, DSSTDTC, DSSTDY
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
