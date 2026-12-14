# Roche coding assessment

## Question 1 exploration

Use R 4.5.1 for the explored environment. `renv.lock` pins the Question 1 dependencies, including `renv` 1.3.1, `sdtm.oak` 0.2.0, `pharmaverseraw` 0.1.1 and `dplyr` 1.2.1. The Question 1 build uses `pharmaverseraw::ds_raw` as its sole Pharmaverse dataset.

Restore the project packages from the repository root.

```sh
Rscript -e 'renv::restore()'
```

The exploratory script shows the raw data structure, missing values, and frequencies for visits and disposition reasons. It also checks exported study days against `RFSTDTC` from `pharmaversesdtm::dm`. Run the DS creation script first so the comparison uses the latest CSV. In RStudio, source the exploration script and open `study_day_review` to inspect the comparison by record.

```sh
Rscript question_1_sdtm/00_explore_data.R > question_1_sdtm/00_explore_data.log 2>&1
```

## Question 1 DS creation

Place the supplied `study_ct.csv` in the Git-ignored `references/` directory, then run the [DS creation script](question_1_sdtm/01_create_ds_domain.R) from the repository root.

```sh
Rscript question_1_sdtm/01_create_ds_domain.R > question_1_sdtm/01_create_ds_domain.log 2>&1
```

The script follows the [Pharmaverse AE workflow](https://pharmaverse.github.io/examples/sdtm/ae.html) and writes [ds.csv](question_1_sdtm/ds.csv) with the 12 requested variables. It builds `USUBJID` by joining the raw `STUDY` and `PATNUM` values with a hyphen. For this assessment, it treats the recorded randomisation date as study day 1. `DSSTDY` is missing for the 52 screen failures with no randomisation record. If study terminology has no mapping for an unscheduled visit such as `Unscheduled 8.2`, the script uses the uppercase raw label for `VISIT` and its fractional number for `VISITNUM`. In RStudio, source the script to inspect the final dataframe, `ds_clean`.

### Question 1 tests

Run this command from the repository root after restoring the R packages and placing `references/study_ct.csv`.

```sh
Rscript question_1_sdtm/tests/run_tests.R
```

The runner rebuilds `ds.csv` and uses `testthat` 3.3.2 to check the R dataframe and CSV. The [tests](question_1_sdtm/tests/test-ds-domain.R) cover column types, row preservation, event and visit mappings, date precision, and study days. The report lists each test group and the number of checks that passed.

Use this command to capture both the build and test results in the assessment log.

```sh
Rscript question_1_sdtm/tests/run_tests.R > question_1_sdtm/01_create_ds_domain.log 2>&1
```

## Question 2 ADSL creation

Run the [ADSL creation script](question_2_adam/create_adsl.R) from the repository root. It uses `admiral` 1.6.1 and the five packaged SDTM domains specified in the assessment.

```sh
Rscript question_2_adam/create_adsl.R > question_2_adam/create_adsl.log 2>&1
```

The script writes [adsl.csv](question_2_adam/adsl.csv) and automatically runs the [Question 2 tests](question_2_adam/tests/test-adsl.R) when invoked with `Rscript`. The command captures the build and named test results in [create_adsl.log](question_2_adam/create_adsl.log). The final dataframe, `adsl_clean`, combines the DM identifiers, demographics, and treatment arms with the assessment derivations. It retains treatment end and its time imputation flag to support the last-known-alive calculation.

The specified `ITTFL` rule uses whether `ARM` is populated, which includes `Screen Failure` in the supplied data. `LSTAVLDT` uses the latest complete VS, AE, DS, or treatment end date.

### Question 2 tests

You can also run the standalone test runner from the repository root.

```sh
Rscript question_2_adam/tests/run_tests.R
```

## Question 3 adverse event reporting

Run the [AE summary script](question_3_tlg/01_create_ae_summary_table.R) from the repository root.

```sh
Rscript question_3_tlg/01_create_ae_summary_table.R > question_3_tlg/01_create_ae_summary_table.log 2>&1
```

The script uses `gtsummary` 2.7.0 and `gt` 1.4.0 to write [ae_summary_table.html](question_3_tlg/ae_summary_table.html). The table reports the number and percentage of participants with a treatment-emergent adverse event by actual treatment arm, with reported terms indented under their primary system organ class. Classes and terms within each class are ordered by the number of affected participants. Denominators include everyone flagged for the safety population in the packaged ADSL.

The [visualisations script](question_3_tlg/02_create_visualizations.R) prepares the severity distribution using `gtsummary` and exports a [stacked bar chart](question_3_tlg/ae_severity_distribution.png) using `ggplot2`. It counts all ADAE records in the safety population by actual treatment arm and severity, consistent with the sample plot. The bar segments show the severity counts and the x-axis labels show the arm totals.

The [top 10 AE incidence plot](question_3_tlg/top_10_ae_incidence.png) ranks reported terms by the number of distinct safety participants with each event. Ties are ordered alphabetically. Incidence uses all 254 safety participants in ADSL as the denominator, including participants with no recorded AEs. The error bars show 95% Clopper–Pearson binomial confidence intervals for each term.

```sh
Rscript question_3_tlg/02_create_visualizations.R > question_3_tlg/02_create_visualizations.log 2>&1
```

### Question 3 tests

Both Question 3 scripts automatically run the full test suite when launched with `Rscript` from the repository root. The [test runner](question_3_tlg/tests/run_tests.R) rebuilds all three outputs in a temporary directory. It compares every TEAE table cell with participant counts from ADAE and ADSL, checks the severity counts and labels against ADAE, and verifies the top 10 rankings, incidence estimates and exact confidence intervals.

The logs list each passing test group and its check count, followed by the total.

To run the tests on their own, use the standalone runner.

```sh
Rscript question_3_tlg/tests/run_tests.R
```
