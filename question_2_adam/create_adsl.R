# Question 2 | ADaM Subject-Level Analysis Dataset (ADSL)
# Last Updated: 14/12/2026
# Author: Natalie Marryatt
# Run from the repository root with Rscript question_2_adam/create_adsl.R.

withCallingHandlers(
  suppressPackageStartupMessages(library(dplyr)),
  warning = function(w) {
    if (grepl("^package .dplyr. was built under R version ", conditionMessage(w))) {
      invokeRestart("muffleWarning")
    }
  }
)

## Set Up Data ======
dm <- pharmaversesdtm::dm  # demographics
vs <- pharmaversesdtm::vs  # vital signs
ex <- pharmaversesdtm::ex  # exposure
ds <- pharmaversesdtm::ds  # disposition
ae <- pharmaversesdtm::ae  # adverse events

## Derive Age Groups and Population Flag ======
age_group_definition <- admiral::exprs(
  ~condition,             ~AGEGR9,    ~AGEGR9N,
  AGE < 18,               "<18",      1L,
  AGE >= 18 & AGE <= 50,  "18 - 50",  2L,
  AGE > 50,               ">50",      3L
)

# Populated ARM includes screen failures.
adsl <- dm %>%
  admiral::convert_blanks_to_na() %>%
  select(-DOMAIN) %>%
  admiral::derive_vars_cat(definition = age_group_definition) %>%
  mutate(ITTFL = if_else(is.na(ARM), "N", "Y"))

## Prepare Qualifying Exposure Records ======
prepare_exposure_dates <- function(ex) {
  # Zero doses qualify for placebo only.
  ex %>%
    filter(EXDOSE > 0 | (EXDOSE == 0 & grepl("PLACEBO", EXTRT, fixed = TRUE))) %>%
    # "h" allows imputation of hours, minutes, and seconds.
    admiral::derive_vars_dtm(
      new_vars_prefix = "TRTS",
      dtc = EXSTDTC,
      highest_imputation = "h",
      time_imputation = "00:00:00",
      preserve = TRUE,
      ignore_seconds_flag = FALSE
    ) %>%
    admiral::derive_vars_dtm(
      new_vars_prefix = "TRTE",
      dtc = EXENDTC,
      highest_imputation = "h",
      time_imputation = "last",
      preserve = TRUE,
      ignore_seconds_flag = FALSE
    ) %>%
    # Leave seconds-only start flags blank.
    mutate(TRTSTMF = na_if(TRTSTMF, "S"))
}

ex_dates <- prepare_exposure_dates(ex)

## Derive Treatment Start and End ======
# EXSEQ breaks datetime ties.
adsl <- adsl %>%
  admiral::derive_vars_merged(
    dataset_add = ex_dates,
    by_vars = admiral::exprs(STUDYID, USUBJID),
    filter_add = !is.na(TRTSDTM),
    order = admiral::exprs(TRTSDTM, EXSEQ),
    new_vars = admiral::exprs(TRTSDTM, TRTSTMF),
    mode = "first"
  ) %>%
  admiral::derive_vars_merged(
    dataset_add = ex_dates,
    by_vars = admiral::exprs(STUDYID, USUBJID),
    filter_add = !is.na(TRTEDTM),
    order = admiral::exprs(TRTEDTM, EXSEQ),
    new_vars = admiral::exprs(TRTEDTM, TRTETMF),
    mode = "last"
  )

## Derive Last Known Alive Date ======
# Vital signs need at least one result. Use complete dates only.
last_alive <- bind_rows(
  vs %>%
    filter(!is.na(VSSTRESN) | !is.na(na_if(trimws(VSSTRESC), ""))) %>%
    transmute(STUDYID, USUBJID, alive_date = admiral::convert_dtc_to_dt(VSDTC)),
  ae %>%
    transmute(STUDYID, USUBJID, alive_date = admiral::convert_dtc_to_dt(AESTDTC)),
  ds %>%
    transmute(STUDYID, USUBJID, alive_date = admiral::convert_dtc_to_dt(DSSTDTC)),
  adsl %>%
    transmute(STUDYID, USUBJID, alive_date = as.Date(TRTEDTM, tz = "UTC"))
) %>%
  filter(!is.na(alive_date)) %>%
  summarise(LSTAVLDT = max(alive_date), .by = c(STUDYID, USUBJID))

## Select and Export Final ADSL ======
# Keep all DM participants.
adsl <- adsl %>%
  left_join(last_alive, by = c("STUDYID", "USUBJID"), relationship = "one-to-one")

# Retain treatment end and its flag for traceability.
adsl_clean <- adsl %>%
  select(
    STUDYID, USUBJID, SUBJID, SITEID,
    AGE, AGEU, AGEGR9, AGEGR9N, SEX, RACE, ETHNIC,
    ARMCD, ARM, ACTARMCD, ACTARM, ITTFL,
    TRTSDTM, TRTSTMF, TRTEDTM, TRTETMF, LSTAVLDT
  )

# Write full timestamps to CSV.
output_path <- "question_2_adam/adsl.csv"
write.csv(
  adsl_clean %>%
    mutate(across(c(TRTSDTM, TRTEDTM), ~ format(.x, "%Y-%m-%dT%H:%M:%S", tz = "UTC"))),
  file = output_path,
  row.names = FALSE,
  na = ""
)

cat(sprintf(
  "Created %s with %d rows and %d variables for %d participants.\n",
  output_path, nrow(adsl_clean), ncol(adsl_clean), n_distinct(adsl_clean$USUBJID)
))
cat(sprintf("Participants with a treatment start: %d\n", sum(!is.na(adsl_clean$TRTSDTM))))
cat(sprintf("Participants with a treatment end: %d\n", sum(!is.na(adsl_clean$TRTEDTM))))
cat(sprintf("Participants with a last known alive date: %d\n", sum(!is.na(adsl_clean$LSTAVLDT))))

## Run Submission Checks ======
# Run tests when invoked with Rscript.
if (sys.nframe() == 0L) {
  source("question_2_adam/tests/run_tests.R")
  run_adsl_tests(environment())
}
