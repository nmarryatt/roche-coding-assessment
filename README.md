# Clinical Data Programming Assessment

- **Candidate** Natalie Marryatt
- **Position** Analytical Data Scientist Programmer
- **Languages** R and Python

## Overview

This repository contains my solutions to the four technical assessment questions. Questions 1–3 cover SDTM and ADaM dataset creation and clinical safety reporting. Question 4 is a generative AI assistant that translates natural-language questions into filters for adverse event data.

## Repository structure

The `main` branch contains the submission. The tree highlights the files used to run and review each question.

| Directory | Purpose |
|---|---|
| [question_1_sdtm/](question_1_sdtm/) | Create the SDTM Disposition (DS) domain with `sdtm.oak`. |
| [question_2_adam/](question_2_adam/) | Create the ADaM Subject-Level Analysis Dataset (ADSL) with `admiral`. |
| [question_3_tlg/](question_3_tlg/) | Produce an adverse event summary table and two visualisations with `gtsummary`, `gt`, and `ggplot2`. |
| [question_4_python/](question_4_python/) | Query adverse event data using LangChain, Pydantic, and pandas. |

```text
.
├── question_1_sdtm/                  # SDTM disposition
│   ├── 00_explore_data.R              # Source exploration and study-day cross-check
│   ├── 01_create_ds_domain.R         # Build the DS dataset
│   ├── 01_create_ds_domain.log
│   ├── ds.csv
│   └── tests/
├── question_2_adam/                  # ADaM subject-level dataset
│   ├── create_adsl.R                 # Build the ADSL dataset
│   ├── create_adsl.log
│   ├── adsl.csv
│   └── tests/
├── question_3_tlg/                   # Adverse event reporting
│   ├── 01_create_ae_summary_table.R  # Build the TEAE summary table
│   ├── 01_create_ae_summary_table.log
│   ├── 02_create_visualizations.R    # Build the severity and incidence plots
│   ├── 02_create_visualizations.log
│   ├── ae_summary_table.html
│   ├── ae_severity_distribution.png
│   ├── top_10_ae_incidence.png
│   └── tests/
├── question_4_python/                # GenAI clinical data assistant
│   ├── 01_gen_ai.py                  # Run a natural-language query
│   ├── live_api_results.log
│   ├── requirements.txt              # Pinned Python dependencies
│   └── tests/
└── renv.lock                         # Pinned R dependencies
```

## Setup and reproducibility

Run all commands from the repository root.

### R environment

Questions 1–3 were developed with **R 4.5.1**. The project uses `renv` to activate a local package library and restore the versions in [renv.lock](renv.lock).

```sh
Rscript -e 'renv::restore()'
```

For Q1, create a local `references/` directory and place the assessment's supplied `study_ct.csv` in it. Use the study terminology file that includes the `C66727`, `VISIT`, and `VISITNUM` mappings. The `references/` directory is Git-ignored.

### Python environment

Question 4 was developed with **Python 3.13.5**, recorded in [.python-version](.python-version). Install the pinned packages from [requirements.txt](question_4_python/requirements.txt).

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r question_4_python/requirements.txt
```

After restoring the R packages, generate Q4's local input file from `pharmaversesdtm::ae`.

```sh
Rscript -e 'write.csv(pharmaversesdtm::ae, "question_4_python/adae.csv", row.names = FALSE, na = "")'
```

## Running the scripts

### Question 1 · SDTM Disposition

```sh
Rscript question_1_sdtm/01_create_ds_domain.R > question_1_sdtm/01_create_ds_domain.log 2>&1
```

The script writes [ds.csv](question_1_sdtm/ds.csv). To inspect the raw data and repeat the independent study-day cross-check, run `Rscript question_1_sdtm/00_explore_data.R` after creating DS.

### Question 2 · ADaM ADSL

```sh
Rscript question_2_adam/create_adsl.R > question_2_adam/create_adsl.log 2>&1
```

The script writes [adsl.csv](question_2_adam/adsl.csv).

### Question 3 · Adverse event reporting

```sh
Rscript question_3_tlg/01_create_ae_summary_table.R > question_3_tlg/01_create_ae_summary_table.log 2>&1
Rscript question_3_tlg/02_create_visualizations.R > question_3_tlg/02_create_visualizations.log 2>&1
```

The outputs are the [TEAE summary table](question_3_tlg/ae_summary_table.html), [severity distribution plot](question_3_tlg/ae_severity_distribution.png), and [top 10 AE incidence plot](question_3_tlg/top_10_ae_incidence.png).

### Question 4 · GenAI clinical data assistant

**Offline examples.** Run the three example questions and the test suite with mocked model responses. An API key is only required for live mode.

```sh
python question_4_python/tests/test_gen_ai.py -v
```

**Live queries (optional).** Set `OPENAI_API_KEY` in your terminal and select a model that supports JSON mode. The saved live run used `gpt-4.1-mini`. Set `OPENAI_MODEL` or pass `--model` on the command line.

In zsh, paste your key at the hidden prompt. Run the query in the same terminal.

```zsh
read -rs 'OPENAI_API_KEY?Paste your API key and press Enter: ' && export OPENAI_API_KEY
```

```sh
python question_4_python/01_gen_ai.py --model gpt-4.1-mini \
  "Which participants had an adverse event that required hospitalisation?"
```

To rerun and save the three live examples together with their checks, run the command below. A failed run leaves the output in the pending log for review.

```sh
python question_4_python/tests/test_gen_ai.py --live --model gpt-4.1-mini -v \
  > question_4_python/live_api_results.pending.log 2>&1 &&
  mv question_4_python/live_api_results.pending.log question_4_python/live_api_results.log
```

## Key assumptions and methodological decisions

### Question 1 · SDTM Disposition

- The DS build uses `pharmaverseraw::ds_raw` and the supplied study terminology. `USUBJID` combines the study suffix and the raw participant number, for example `01-701-1015`.
- The study terminology supplies standard disposition terms and visit mappings. For unmapped unscheduled visits, the script uses the uppercase source label and takes the fractional visit number from the label. Collection dates retain date-only precision when the time is missing.
- `DSSEQ` numbers events within each participant by event date. Source row order breaks ties.
- The recorded randomisation date is study day 1. The build leaves `DSSTDY` missing for the 52 screen failures who have no randomisation record. The exploration script independently checked the rule against `DM.RFSTDTC` and found agreement on all 254 randomisation dates.

### Question 2 · ADaM ADSL

- DM supplies one row per participant. The output retains all 28 DM columns and adds the six requested variables.
- Treatment start uses the earliest qualifying exposure with a complete date. Positive doses qualify, as do zero-dose placebo records. Missing time components are set to zero. Seconds-only imputation leaves `TRTSTMF` blank.
- `ITTFL` follows the assessment's populated-`ARM` rule. In the supplied DM, this assigns `Y` to participants whose arm is labelled `Screen Failure`.
- `LSTAVLDT` is the latest complete date across qualifying vital signs, AE onset, disposition, and exposure end records. The exposure end date feeds this calculation directly.

### Question 3 · Adverse event reporting

- The safety population comes from `SAFFL == "Y"` in packaged ADSL. The table uses `TRTEMFL == "Y"` events from safety participants and counts each participant once per row. Reported terms are nested under their primary system organ class.
- Both plots include all reported AE records in the safety population. The severity chart counts event records by actual treatment arm. The incidence plot counts each participant once per reported term.
- The incidence denominator is the full safety population of **254**. The sample shows **225** subjects, which matches those with AE records. Using ADSL retains the 29 safety participants without recorded AEs.
- The top 10 ranking breaks ties alphabetically. The intervals are two-sided 95% Clopper–Pearson exact binomial intervals.

### Question 4 · GenAI clinical data assistant

- LangChain supplies the AE schema and observed category values to the model. The model proposes one column and one value. Pydantic validates the response, and pandas applies the filter locally and returns unique participant IDs and their count.
- Terms and organ classes support literal partial matching. Categories, flags, identifiers, codes, and study days use exact matching. A calendar date can match a timestamp recorded on that day.
- The assistant supports one filter per question. Offline tests use mocked responses. Live testing checks the model's interpretation against the expected filter, count, and participant IDs.

## Validation

I restored all **95 pinned R package versions** into a temporary project library and reran the four build scripts for Questions 1–3. Their **104 checks** passed. The two Q3 scripts run the same suite.

| Question | Checks performed | Execution evidence |
|---|---|---|
| Q1 | **41 checks.** Verified 850 records, 12 variables, unique event keys, terminology, dates, and study days. | [DS build log](question_1_sdtm/01_create_ds_domain.log) |
| Q2 | **28 checks.** Verified 306 rows, 34 columns, one row per participant, and the age, exposure, population flag, and last-known-alive derivations. | [ADSL build log](question_2_adam/create_adsl.log) |
| Q3 | **35 checks.** Verified table counts and denominators, severity plot values, and the top 10 rankings, incidence estimates, and confidence intervals. | [Table log](question_3_tlg/01_create_ae_summary_table.log) · [Visualisations log](question_3_tlg/02_create_visualizations.log) |
| Q4 | **8 tests.** Checked response validation and participant filtering. The live examples returned 19 participants for hospitalisation, 161 for resolved events, and 13 for onset on study day 1. | [Live run log](question_4_python/live_api_results.log) |
