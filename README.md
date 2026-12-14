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

The script follows the [Pharmaverse AE workflow](https://pharmaverse.github.io/examples/sdtm/ae.html) and writes [ds.csv](question_1_sdtm/ds.csv) with the 12 requested variables. It builds `USUBJID` by joining the two-digit study suffix and `PATNUM` with a hyphen. For this assessment, it treats the recorded randomisation date as study day 1. `DSSTDY` is missing for the 52 screen failures with no randomisation record. If study terminology has no mapping for an unscheduled visit such as `Unscheduled 8.2`, the script uses the uppercase raw label for `VISIT` and its fractional number for `VISITNUM`. In RStudio, source the script to inspect the final dataframe, `ds_clean`.

### Question 1 tests

Running the DS creation script with `Rscript` automatically runs the [Question 1 tests](question_1_sdtm/tests/test-ds-domain.R). The build command above captures the results in [01_create_ds_domain.log](question_1_sdtm/01_create_ds_domain.log).

You can also run the standalone test runner from the repository root.

```sh
Rscript question_1_sdtm/tests/run_tests.R
```

## Question 2 ADSL creation

Run the [ADSL creation script](question_2_adam/create_adsl.R) from the repository root. It uses `admiral` 1.6.1 and the five packaged SDTM domains specified in the assessment.

```sh
Rscript question_2_adam/create_adsl.R > question_2_adam/create_adsl.log 2>&1
```

The script writes [adsl.csv](question_2_adam/adsl.csv) and automatically runs the [Question 2 tests](question_2_adam/tests/test-adsl.R) when invoked with `Rscript`. The command captures the build and named test results in [create_adsl.log](question_2_adam/create_adsl.log). The final dataframe, `adsl_clean`, retains all 28 DM columns in source order and appends the six requested variables. Complete dates from qualifying `EXENDTC` records feed directly into `LSTAVLDT`.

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

The [top 10 AE incidence plot](question_3_tlg/top_10_ae_incidence.png) counts each participant once per reported AE term and breaks ranking ties alphabetically. The sample shows 225 subjects, which matches the number of safety participants with an AE record in ADAE. This plot uses the full safety population of 254 from ADSL so the denominator includes the 29 participants without recorded AEs. The error bars show 95% Clopper–Pearson binomial confidence intervals for each term.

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

## Question 4 clinical data assistant

Open the repository root in VS Code and select `.venv/bin/python` as the Python interpreter. Use Python 3.13.5, as recorded in [.python-version](.python-version). From the repository root, create the virtual environment and install the exact versions in [requirements.txt](question_4_python/requirements.txt).

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r question_4_python/requirements.txt
```

After restoring the R environment with `renv::restore()`, generate the local input CSV from `pharmaversesdtm::ae`. The project names this file `adae.csv`.

```sh
Rscript -e 'write.csv(pharmaversesdtm::ae, "question_4_python/adae.csv", row.names = FALSE, na = "")'
```

[01_gen_ai.py](question_4_python/01_gen_ai.py) describes all 35 AE columns to the model, including event terms, severity, seriousness, causality, outcomes, hospitalisation, and event dates. LangChain prompts the model to return one `target_column` and `filter_value` in JSON. The model receives the question, definitions of the available columns, and recorded choices for categorical fields. Pandas applies the validated filter locally and returns the count and list of unique participant IDs.

The two-field query format supports a single filter per question. Terms and organ classes allow partial text matches. Categories, flags, identifiers, codes, and study days use exact matching. A calendar date matches both date-only values and timestamps on that date. Questions that require combining conditions, date ranges, or counting event records fall outside this format. When a question explicitly combines a recorded severity with a named organ class, such as severe cardiac adverse events, the script rejects it before calling the model.

Run the three example queries and validation checks with mocked model responses. The examples cover events requiring hospitalisation, events that fully resolved, and events that started on study day 1.

```sh
python question_4_python/tests/test_gen_ai.py
```

To regenerate the live results log, export `OPENAI_API_KEY` and run the command below. The three examples call OpenAI. The other seven tests run offline. The log records the model, the responses, a pass line for each verified filter and participant result, and the overall test status. A failed run leaves its output in the pending log for review.

```sh
python question_4_python/tests/test_gen_ai.py --live --model gpt-4.1-mini -v \
  > question_4_python/live_api_results.pending.log 2>&1 &&
  mv question_4_python/live_api_results.pending.log question_4_python/live_api_results.log
```

For a live question, set `OPENAI_API_KEY` and `OPENAI_MODEL` in your terminal. Use an OpenAI model that supports JSON mode. You can also pass the model ID with `--model`.

```sh
python question_4_python/01_gen_ai.py "Which participants reported headache?"
```
