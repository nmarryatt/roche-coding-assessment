# Question 3 | Treatment-Emergent Adverse Event Summary
# Run from the repository root with Rscript question_3_tlg/01_create_ae_summary_table.R.

suppressPackageStartupMessages(library(dplyr))

## Set Up Data ======
adae <- pharmaverseadam::adae  # adverse event records
adsl <- pharmaverseadam::adsl  # one row per participant

## Select the Safety Population and TEAEs ======
# ADSL supplies the denominators, including participants with no TEAEs.
safety_adsl <- adsl %>%
  filter(SAFFL == "Y")

teae <- adae %>%
  filter(SAFFL == "Y", TRTEMFL == "Y")

if (interactive()) {
  View(adae)
  check_teae <- teae %>%
    select(STUDYID, USUBJID, TRTEMFL, AESOC, AETERM, ACTARM)
  View(check_teae)
}

## Build the Summary Table ======
overall_label <- "Treatment Emergent AEs"

# The subject ID ensures repeat events count once within each row.
ae_summary <- teae %>%
  gtsummary::tbl_hierarchical(
    variables = c(AESOC, AETERM),
    by = ACTARM,
    id = USUBJID,
    denominator = safety_adsl,
    overall_row = TRUE,
    label = "..ard_hierarchical_overall.." ~ overall_label,
    statistic = everything() ~ "{n} ({p}%)",
    digits = everything() ~ list(n = 0L, p = function(x) sprintf("%.1f", 100 * x))
  ) %>%
  gtsummary::add_overall(last = TRUE, col_label = "**Total**  \nN = {N}") %>%
  # Sort classes and their reported terms by the number of affected participants.
  gtsummary::sort_hierarchical()

## Export the Summary Table ======
ae_summary_html <- ae_summary %>%
  gtsummary::as_gt(id = "teae-summary") %>%
  gt::tab_header(title = "Treatment-Emergent Adverse Events") %>%
  gt::tab_source_note(
    "n (%) is the number and percentage of safety participants with at least one event in the row."
  )

output_file <- "ae_summary_table.html"
output_dir <- "question_3_tlg"
gt::gtsave(ae_summary_html, filename = output_file, path = output_dir)

cat(sprintf(
  "Created %s for %d safety participants.\n",
  file.path(output_dir, output_file), nrow(safety_adsl)
))
cat(sprintf("Participants with any TEAE: %d\n", n_distinct(teae$STUDYID, teae$USUBJID)))

## Run Submission Checks ======
if (sys.nframe() == 0L) {
  source("question_3_tlg/tests/run_tests.R")
  run_q3_tests()
}
