# Question 1 | SDTM Disposition (DS)
# Run from the repository root with Rscript question_1_sdtm/01_create_ds_domain.R.

suppressPackageStartupMessages(library(dplyr))

# 1. Read the source data.
ds_raw <- pharmaverseraw::ds_raw
dm <- pharmaversesdtm::dm

# 2. Create OAK keys so mappings stay attached to the correct record.
ds_source <- ds_raw %>%
  sdtm.oak::generate_oak_id_vars(pat_var = "PATNUM", raw_src = "ds_raw")
oak_keys <- sdtm.oak::oak_id_vars()

# 3. Read the study controlled terminology.
study_ct <- sdtm.oak::read_ct_spec("references/study_ct.csv")

# 4. Start the target with DSTERM, the DS topic variable.
# The form uses "Other, specify" text in preference to IT.DSTERM.
ds_source <- ds_source %>%
  mutate(reported_term = coalesce(OTHERSP, IT.DSTERM))

ds <- sdtm.oak::assign_no_ct(
  raw_dat = ds_source,
  raw_var = "reported_term",
  tgt_var = "DSTERM"
)

# 5. Map the identifiers, qualifiers and timing variables.
# In this pilot study, the raw PATNUM matches SITEID-SUBJID in DM.
subject_ids <- dm %>%
  transmute(STUDYID, PATNUM = paste(SITEID, SUBJID, sep = "-"), USUBJID)

source_fields <- ds_source %>%
  select(all_of(oak_keys), STUDYID = STUDY, PATNUM, IT.DSDECOD, OTHERSP, INSTANCE)

ds <- ds %>%
  left_join(source_fields, by = oak_keys, relationship = "one-to-one") %>%
  left_join(subject_ids, by = c("STUDYID", "PATNUM"), relationship = "many-to-one") %>%
  mutate(DOMAIN = "DS")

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

# Apply the form's Other-event rule and map randomisation separately from C66727.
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

# Match the raw visit label to the study visit number and name.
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
  select(-visit_key, -sv_visitnum, -sv_visit)

# Map the collection date and time separately from the date of the event.
ds <- ds %>%
  sdtm.oak::assign_datetime(
    raw_dat = ds_source,
    raw_var = c("DSDTCOL", "DSTMCOL"),
    raw_fmt = c("mm-dd-yyyy", "H:M"),
    tgt_var = "DSDTC"
  ) %>%
  sdtm.oak::assign_datetime(
    raw_dat = ds_source,
    raw_var = "IT.DSSTDAT",
    raw_fmt = "mm-dd-yyyy",
    tgt_var = "DSSTDTC"
  )

# 6. Derive study day and sequence number from the mapped event date.
# RFSTDTC is day 1. A missing reference date gives a missing study day.
# Use source row order to break same-day ties.
ds <- ds %>%
  sdtm.oak::derive_study_day(
    dm_domain = dm,
    tgdt = "DSSTDTC",
    refdt = "RFSTDTC",
    study_day_var = "DSSTDY"
  ) %>%
  sdtm.oak::derive_seq(
    tgt_var = "DSSEQ",
    rec_vars = c("STUDYID", "USUBJID", "DSSTDTC", "oak_id"),
    sbj_vars = c("STUDYID", "USUBJID")
  ) %>%
  mutate(across(c(DSDTC, DSSTDTC), as.character))

# 7. Keep the 12 requested variables in assessment order and export the result.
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
