# Question 2 | ADaM Subject-Level Analysis Dataset (ADSL)
# Run from the repository root with Rscript question_2_adam/create_adsl.R.

suppressPackageStartupMessages(library(dplyr))

# 1. Read the packaged SDTM inputs specified in the assessment.
dm <- admiral::convert_blanks_to_na(pharmaversesdtm::dm)
vs <- pharmaversesdtm::vs
ex <- pharmaversesdtm::ex
ds <- pharmaversesdtm::ds
ae <- pharmaversesdtm::ae

# 2. Add the age group label and code to DM using the same definition.
age_group_definition <- admiral::exprs(
  ~condition,             ~AGEGR9,    ~AGEGR9N,
  AGE < 18,               "<18",      1L,
  AGE >= 18 & AGE <= 50,  "18 - 50",  2L,
  AGE > 50,               ">50",      3L
)

dm <- dm %>%
  admiral::derive_vars_cat(definition = age_group_definition)

# 3. Start ADSL from the enriched DM data and add the population flag.
# The assessment defines ITTFL by whether ARM is populated.
# In the supplied DM, "Screen Failure" is a populated ARM value.
adsl <- dm %>%
  select(-DOMAIN) %>%
  mutate(ITTFL = if_else(is.na(ARM), "N", "Y"))

# 4. Prepare dates for qualifying exposure records.
# A zero dose counts only when the treatment is placebo.
valid_ex <- ex %>%
  filter(EXDOSE > 0 | (EXDOSE == 0 & grepl("PLACEBO", EXTRT, fixed = TRUE)))

# Require complete calendar dates. Fill missing times to start or end of day.
ex_dates <- valid_ex %>%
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
  # The assessment leaves the start flag blank when only seconds were imputed.
  mutate(TRTSTMF = na_if(TRTSTMF, "S"))

# 5. Select the earliest start and latest end. EXSEQ breaks datetime ties.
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

# 6. Take the latest complete date across all four sources.
# Vital signs qualify when either result field is populated. Calendar dates are not imputed.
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

# 7. Keep identifiers, demographic and arm fields, and the assessment derivations.
adsl <- adsl %>%
  left_join(last_alive, by = c("STUDYID", "USUBJID"), relationship = "one-to-one")

adsl_clean <- adsl %>%
  select(
    STUDYID, USUBJID, SUBJID, SITEID,
    AGE, AGEU, AGEGR9, AGEGR9N, SEX, RACE, ETHNIC,
    ARMCD, ARM, ACTARMCD, ACTARM, ITTFL,
    TRTSDTM, TRTSTMF, TRTEDTM, TRTETMF, LSTAVLDT
  )

# Preserve hours, minutes and seconds in the CSV while retaining R datetime types in adsl_clean.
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
