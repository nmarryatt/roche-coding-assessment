# Run from the repository root with Rscript question_1_sdtm/tests/run_tests.R.
# Run the checks against an existing DS build.
run_ds_tests <- function(ds_build) {
  withCallingHandlers(
    library(testthat),
    warning = function(w) {
      if (grepl("^package .testthat. was built under R version ", conditionMessage(w))) {
        invokeRestart("muffleWarning")
      }
    }
  )
  test_env <- new.env(parent = ds_build)
  test_env$ds_export <- read.csv(ds_build$output_path, na.strings = "")

  reporter <- SummaryReporter$new(show_praise = FALSE)
  test_results <- test_dir("question_1_sdtm/tests", reporter = reporter, env = test_env)
  results <- as.data.frame(test_results)

  cat("\nQuestion 1 test results\n")
  cat(sprintf("- %s (%d checks passed)\n", results$test, results$passed), sep = "")
  cat(sprintf(
    "\n%d test groups. %d checks passed, %d failures, %d warnings, %d skipped groups.\n",
    nrow(results), sum(results$passed), sum(results$failed) + sum(results$error),
    sum(results$warning), sum(results$skipped)
  ))
}

# Rebuild DS when this runner is called directly.
if (sys.nframe() == 0L) {
  ds_build <- new.env()
  sys.source("question_1_sdtm/01_create_ds_domain.R", envir = ds_build)
  run_ds_tests(ds_build)
}
