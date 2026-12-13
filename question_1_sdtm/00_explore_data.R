# Exploratory analysis for Question 1 | SDTM Disposition (DS)
# Date: 13/12/2026
# Author: Natalie Marryatt
# Run from the repository root.
suppressPackageStartupMessages(library(dplyr))

ds_raw <- pharmaverseraw::ds_raw
dm_raw <- pharmaverseraw::dm_raw
study_ct <- sdtm.oak::read_ct_spec("references/study_ct.csv")
sdtmig <- read.csv("references/SDTMIG_v3.4.csv", check.names = FALSE)

# Published companion domains help investigate rules missing from the eCRF.
dm <- pharmaversesdtm::dm
sv <- pharmaversesdtm::sv

cat("\nRaw data structure\n")
glimpse(ds_raw)

if (interactive()) {
  View(ds_raw)
}

profile <- function(data, name) {
  missing <- vapply(data, function(x) sum(is.na(x)), integer(1))
  cat("\n", name, " (", nrow(data), " rows x ", ncol(data), " columns)\n", sep = "")
  print(data.frame(
    variable = names(data),
    type = vapply(data, typeof, character(1)),
    class = vapply(data, function(x) paste(class(x), collapse = "/"), character(1)),
    missing = missing,
    percent_missing = round(100 * missing / nrow(data), 1),
    blank = vapply(data, function(x) {
      sum(is.character(x) & trimws(as.character(x)) == "", na.rm = TRUE)
    }, integer(1)),
    distinct_nonmissing = vapply(data, function(x) n_distinct(x, na.rm = TRUE), integer(1))
  ), row.names = FALSE)
}

profile(ds_raw, "Raw disposition")
profile(dm_raw, "Raw demographics (reference-date candidate)")
profile(study_ct, "Study terminology")
profile(dm, "Published demographics (DM)")
profile(sv, "Published subject visits (SV)")

cat("\nRaw categorical values and frequencies\n")
for (variable in c("STUDY", "SITENM", "INSTANCE", "FORM", "FORML",
                   "IT.DSTERM", "IT.DSDECOD", "OTHERSP")) {
  print(count(ds_raw, .data[[variable]], sort = TRUE, name = "rows") |>
    as.data.frame(), row.names = FALSE)
}

cat("\nSource checks\n")
stopifnot(!anyNA(ds_raw[c("STUDY", "PATNUM")]))
event_date <- as.Date(ds_raw$IT.DSSTDAT, format = "%m-%d-%Y")
collection_date <- as.Date(ds_raw$DSDTCOL, format = "%m-%d-%Y")
print(c(
  records = nrow(ds_raw),
  subjects = n_distinct(ds_raw$STUDY, ds_raw$PATNUM),
  exact_duplicate_rows = sum(duplicated(ds_raw)),
  repeated_subject_visit_rows = sum(duplicated(select(ds_raw, STUDY, PATNUM, INSTANCE))),
  other_reason_and_collected_code = sum(!is.na(ds_raw$OTHERSP) & !is.na(ds_raw$IT.DSDECOD)),
  missing_both_term_sources = sum(is.na(ds_raw$OTHERSP) & is.na(ds_raw$IT.DSTERM)),
  missing_both_code_sources = sum(is.na(ds_raw$OTHERSP) & is.na(ds_raw$IT.DSDECOD)),
  invalid_collection_dates = sum(is.na(collection_date) & !is.na(ds_raw$DSDTCOL)),
  invalid_event_dates = sum(is.na(event_date) & !is.na(ds_raw$IT.DSSTDAT)),
  invalid_collection_times = sum(!is.na(ds_raw$DSTMCOL) &
    !grepl("^([01][0-9]|2[0-3]):[0-5][0-9]$", ds_raw$DSTMCOL)),
  different_collection_and_event_dates = sum(collection_date != event_date, na.rm = TRUE),
  missing_collection_times = sum(is.na(ds_raw$DSTMCOL)),
  recorded_death_dates = sum(!is.na(ds_raw$DEATHDT))
))

# A participant can have several records, including at the same visit.
cat("\nRecords per participant\n")
ds_raw %>%
  count(STUDY, PATNUM, name = "records_per_participant") %>%
  count(records_per_participant, name = "participants") %>%
  print(n = Inf)

cat("\nParticipant and visit combinations with multiple records\n")
ds_raw %>%
  count(STUDY, PATNUM, INSTANCE, name = "records") %>%
  summarise(participant_visits_with_multiple_records = sum(records > 1L)) %>%
  print()

cat("\nWhich event fields are populated together?\n")
ds_raw %>%
  count(
    reported_term_present = !is.na(IT.DSTERM),
    selected_reason_present = !is.na(IT.DSDECOD),
    other_text_present = !is.na(OTHERSP),
    name = "records"
  ) %>%
  print(width = Inf)

cat("\nDS metadata in the supplied SDTMIG v3.4 extract\n")
sdtmig |>
  filter(.data[["Dataset Name"]] == "DS") |>
  select(all_of(c("Variable Name", "Type", "Core"))) |>
  print(row.names = FALSE)

# Review the 12 target variables in the order requested by the assessment.
ds_variables <- c(
  "STUDYID", "DOMAIN", "USUBJID", "DSSEQ", "DSTERM", "DSDECOD", "DSCAT",
  "VISITNUM", "VISIT", "DSDTC", "DSSTDTC", "DSSTDY"
)
visit_variables <- c("VISITNUM", "VISIT")

# The supplied extract defines these two visit variables in SV.
ds_metadata <- sdtmig %>%
  filter(
    (`Dataset Name` == "DS" & `Variable Name` %in% setdiff(ds_variables, visit_variables)) |
      (`Dataset Name` == "SV" & `Variable Name` %in% visit_variables)
  ) %>%
  transmute(
    variable = `Variable Name`,
    label = `Variable Label`,
    type = Type,
    ds_core = if_else(`Dataset Name` == "DS", Core, NA_character_),
    codelist_codes = na_if(`CDISC CT Codelist Code(s)`, ""),
    source_domain = `Dataset Name`,
    notes = `CDISC Notes`
  ) %>%
  arrange(match(variable, ds_variables))

stopifnot(identical(ds_metadata$variable, ds_variables))

cat("\nSDTMIG v3.4 metadata for the 12 assessment variables\n")
ds_metadata %>%
  select(-notes) %>%
  print(row.names = FALSE)
# In RStudio, run View(ds_metadata) to read the full CDISC notes.

cat("\nRaw disposition reasons versus exact collected values in C66727\n")
disposition_terms <- study_ct |> filter(codelist_code == "C66727")
ds_raw |>
  filter(is.na(OTHERSP), IT.DSDECOD != "Randomized") |>
  count(IT.DSDECOD, name = "rows") |>
  mutate(exact_collected_match = IT.DSDECOD %in% disposition_terms$collected_value,
         upper_case_is_standard_term = toupper(IT.DSDECOD) %in% disposition_terms$term_value) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nSubject and study-day reference coverage\n")
dm_keys <- dm |>
  transmute(STUDY = STUDYID, PATNUM = paste(SITEID, SUBJID, sep = "-"),
            USUBJID, RFSTDTC)
stopifnot(!anyDuplicated(dm_keys[c("STUDY", "PATNUM")]),
          !anyDuplicated(dm_keys[c("STUDY", "USUBJID")]))
ds_subjects <- ds_raw |>
  left_join(dm_keys, by = c("STUDY", "PATNUM"), relationship = "many-to-one")
print(ds_subjects |>
  summarise(
    unmatched_rows = sum(is.na(USUBJID)),
    missing_reference_rows = sum(is.na(RFSTDTC)),
    missing_reference_subjects = n_distinct(USUBJID[is.na(RFSTDTC)], na.rm = TRUE),
    randomized_rows = sum(IT.DSDECOD == "Randomized", na.rm = TRUE),
    randomized_on_reference_day = sum(IT.DSDECOD == "Randomized" &
      as.Date(IT.DSSTDAT, "%m-%d-%Y") == as.Date(RFSTDTC), na.rm = TRUE)
  ) |>
  as.data.frame(), row.names = FALSE)

cat("\nVisit lookup coverage and comparison\n")
sv_keys <- sv |> select(STUDYID, USUBJID, VISIT, VISITNUM)
stopifnot(!anyDuplicated(sv_keys[c("STUDYID", "USUBJID", "VISIT")]))
visit_number_ct <- study_ct |>
  filter(codelist_code == "VISITNUM") |>
  transmute(visit_label = toupper(collected_value), ct_visitnum = as.numeric(term_value))
stopifnot(!anyDuplicated(visit_number_ct$visit_label))

ds_subjects |>
  mutate(visit_label = toupper(INSTANCE)) |>
  left_join(sv_keys, by = c("STUDY" = "STUDYID", "USUBJID", "visit_label" = "VISIT"),
            relationship = "many-to-one") |>
  left_join(visit_number_ct, by = "visit_label", relationship = "many-to-one") |>
  count(INSTANCE, ct_visitnum, VISITNUM, name = "rows") |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nSession information\n")
sessionInfo()
