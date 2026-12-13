# Roche coding assessment

## Question 1 exploration

Use R 4.5.1 for the explored environment. `renv.lock` pins the Question 1 dependencies, including `renv` 1.3.1, `sdtm.oak` 0.2.0, `pharmaverseraw` 0.1.1, `pharmaversesdtm` 1.6.0 and `dplyr` 1.2.1. Raw disposition data are distributed with `pharmaverseraw`. Published pilot-study reference data are distributed with `pharmaversesdtm`.

Place your private `study_ct.csv` and `SDTMIG_v3.4.csv` in `references/`. The assessment instructions and annotated eCRF also belong in that Git-ignored directory. Run the following from the repository root.

```sh
Rscript -e 'renv::restore()'
Rscript question_1_sdtm/00_explore_data.R > question_1_sdtm/00_explore_data.log 2>&1
```

The exploratory script profiles the inputs and checks the coverage of the proposed reference data. The exploration log is local and contains input summaries.

## Question 1 DS creation

Run the [DS creation script](question_1_sdtm/01_create_ds_domain.R) from the repository root.

```sh
Rscript question_1_sdtm/01_create_ds_domain.R > question_1_sdtm/01_create_ds_domain.log 2>&1
```

The script follows the [Pharmaverse AE workflow](https://pharmaverse.github.io/examples/sdtm/ae.html) and writes [ds.csv](question_1_sdtm/ds.csv) with the 12 requested variables. It uses the published Demographics data for `USUBJID` and the study reference date, and Subject Visits data for visits absent from the study terminology lookup. `DSSTDY` is missing when the participant's reference date is unavailable. In RStudio, source the script to inspect the final dataframe, `ds_clean`.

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

The script uses `gtsummary` 2.7.0 and `gt` 1.4.0 to write [ae_summary_table.html](question_3_tlg/ae_summary_table.html). The table reports the number and percentage of participants with a treatment-emergent adverse event by actual treatment arm, with reported terms indented under their primary system organ class. Classes and terms within each class are ordered by the number of affected participants. Denominators include everyone flagged for the safety population in the packaged ADSL. The visualisations are pending.
