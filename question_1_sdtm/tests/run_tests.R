# Run from the repository root with Rscript question_1_sdtm/tests/run_tests.R.
# Rebuild DS before testing the R dataframe and the exported CSV.
ds_build <- new.env()
withCallingHandlers(
  {
    library(testthat)
    sys.source("question_1_sdtm/01_create_ds_domain.R", envir = ds_build)
  },
  warning = function(w) {
    # Keep build warnings visible except for these two package-version notices.
    if (grepl("^package .(testthat|dplyr). was built under R version ", conditionMessage(w))) {
      invokeRestart("muffleWarning")
    }
  }
)
ds_build$ds_export <- read.csv(ds_build$output_path, na.strings = "")

reporter <- SummaryReporter$new(show_praise = FALSE)
test_results <- test_dir("question_1_sdtm/tests", reporter = reporter, env = ds_build)
results <- as.data.frame(test_results)

cat("\nQuestion 1 test results\n")
cat(sprintf("- %s (%d checks passed)\n", results$test, results$passed), sep = "")
cat(sprintf(
  "\n%d test groups. %d checks passed, %d failures, %d warnings, %d skipped groups.\n",
  nrow(results), sum(results$passed), sum(results$failed) + sum(results$error),
  sum(results$warning), sum(results$skipped)
))
