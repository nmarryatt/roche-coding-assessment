# Run the checks against an existing ADSL build.
run_adsl_tests <- function(adsl_build) {
  withCallingHandlers(
    library(testthat),
    warning = function(w) {
      if (grepl("^package .testthat. was built under R version ", conditionMessage(w))) {
        invokeRestart("muffleWarning")
      }
    }
  )
  test_env <- new.env(parent = adsl_build)
  test_env$adsl_export <- read.csv(
    adsl_build$output_path, colClasses = "character", na.strings = ""
  )

  reporter <- SummaryReporter$new(show_praise = FALSE)
  test_results <- test_dir("question_2_adam/tests", reporter = reporter, env = test_env)
  results <- as.data.frame(test_results)

  cat("\nQuestion 2 test results\n")
  cat(sprintf("- %s (%d checks passed)\n", results$test, results$passed), sep = "")
  cat(sprintf(
    "\n%d test groups. %d checks passed, %d failures, %d warnings, %d skipped groups.\n",
    nrow(results), sum(results$passed), sum(results$failed) + sum(results$error),
    sum(results$warning), sum(results$skipped)
  ))
}

# Rebuild ADSL when this runner is called directly.
if (sys.nframe() == 0L) {
  adsl_build <- new.env()
  sys.source("question_2_adam/create_adsl.R", envir = adsl_build)
  run_adsl_tests(adsl_build)
}
