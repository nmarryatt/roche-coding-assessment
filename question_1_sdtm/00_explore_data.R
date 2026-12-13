# Run from the repository root. This script profiles inputs for Question 1.
suppressPackageStartupMessages(library(dplyr))

ds_raw <- pharmaverseraw::ds_raw
dm_raw <- pharmaverseraw::dm_raw
study_ct <- sdtm.oak::read_ct_spec("references/study_ct.csv")
sdtmig <- read.csv("references/SDTMIG_v3.4.csv", check.names = FALSE)

# Published companion domains help investigate rules missing from the eCRF.
dm <- pharmaversesdtm::dm
sv <- pharmaversesdtm::sv

profile <- function(data, name) {
  cat("\n", name, " (", nrow(data), " rows x ", ncol(data), " columns)\n", sep = "")
  print(data.frame(
    variable = names(data),
    type = vapply(data, typeof, character(1)),
    class = vapply(data, function(x) paste(class(x), collapse = "/"), character(1)),
    missing = vapply(data, function(x) sum(is.na(x)), integer(1)),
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
print(c(
  subjects = n_distinct(ds_raw$STUDY, ds_raw$PATNUM),
  exact_duplicate_rows = sum(duplicated(ds_raw)),
  repeated_subject_visit_rows = sum(duplicated(select(ds_raw, STUDY, PATNUM, INSTANCE))),
  other_reason_and_collected_code = sum(!is.na(ds_raw$OTHERSP) & !is.na(ds_raw$IT.DSDECOD)),
  missing_both_term_sources = sum(is.na(ds_raw$OTHERSP) & is.na(ds_raw$IT.DSTERM)),
  missing_both_code_sources = sum(is.na(ds_raw$OTHERSP) & is.na(ds_raw$IT.DSDECOD)),
  invalid_collection_dates = sum(is.na(as.Date(ds_raw$DSDTCOL, "%m-%d-%Y")) & !is.na(ds_raw$DSDTCOL)),
  invalid_event_dates = sum(is.na(as.Date(ds_raw$IT.DSSTDAT, "%m-%d-%Y")) & !is.na(ds_raw$IT.DSSTDAT)),
  invalid_collection_times = sum(!is.na(ds_raw$DSTMCOL) &
    !grepl("^([01][0-9]|2[0-3]):[0-5][0-9]$", ds_raw$DSTMCOL)),
  different_collection_and_event_dates = sum(ds_raw$DSDTCOL != ds_raw$IT.DSSTDAT, na.rm = TRUE)
))

cat("\nDS metadata in the supplied SDTMIG v3.4 extract\n")
sdtmig |>
  filter(.data[["Dataset Name"]] == "DS") |>
  select(all_of(c("Variable Name", "Type", "Core"))) |>
  print(row.names = FALSE)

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
