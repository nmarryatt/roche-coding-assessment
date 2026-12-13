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
Rscript question_1_sdtm/01_create_ds_domain.R
```

The current script sets `STUDYID` and `DOMAIN`, retains `PATNUM`, assigns `DSSEQ` by event date within each participant, and derives the event terms, category, and visit fields. The visit lookup uses the study terminology file and published Subject Visits data. The `USUBJID` derivation is pending. In RStudio, source the script to inspect the working dataset.
