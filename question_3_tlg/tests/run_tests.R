# Run from the repository root with Rscript question_3_tlg/tests/run_tests.R.
run_q3_tests <- function() {
  q3_dir <- normalizePath("question_3_tlg", mustWork = TRUE)
  original_dir <- getwd()
  scratch_dir <- tempfile("q3-tests-")
  dir.create(scratch_dir)
  on.exit({
    setwd(original_dir)
    unlink(scratch_dir, recursive = TRUE)
  })

  # Rebuild the outputs in a temporary directory so the tests leave the submission intact.
  setwd(scratch_dir)
  dir.create("question_3_tlg")
  test_env <- new.env()
  for (script in c("01_create_ae_summary_table.R", "02_create_visualizations.R")) {
    invisible(capture.output(sys.source(file.path(q3_dir, script), envir = test_env)))
  }
  test_env$report_dir <- file.path(scratch_dir, "question_3_tlg")
  cat("\nQuestion 3 validation\n")
  reporter <- testthat::SummaryReporter$new(show_praise = FALSE)
  results <- testthat::test_dir(file.path(q3_dir, "tests"), reporter = reporter, env = test_env)
  checks <- as.data.frame(results)

  cat("\nPassed test groups\n")
  cat(sprintf("- %s (%d checks passed)\n", checks$test, checks$passed), sep = "")
  cat(sprintf("Total: %d checks passed across %d test groups.\n", sum(checks$passed), nrow(checks)))
}

if (sys.nframe() == 0L) {
  run_q3_tests()
}
