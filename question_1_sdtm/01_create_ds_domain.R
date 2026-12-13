# Question 1 | SDTM Disposition (DS)
# Run from the repository root with Rscript question_1_sdtm/01_create_ds_domain.R.

suppressPackageStartupMessages(library(dplyr))

# 1. Load the raw disposition records.
ds_raw <- pharmaverseraw::ds_raw

# 2. Set the study and domain identifiers and retain PATNUM.
# OAK keys let later mappings attach values to the correct raw record.
# Keep PATNUM and the other raw columns available for subsequent mappings.
ds <- ds_raw %>%
  sdtm.oak::generate_oak_id_vars(pat_var = "PATNUM", raw_src = "ds_raw") %>%
  rename(STUDYID = STUDY) %>%
  mutate(DOMAIN = "DS") %>%
  relocate(STUDYID, DOMAIN, PATNUM)

# 3. Report the working dataset size.
cat(
  "DS setup:",
  nrow(ds), "records for", n_distinct(ds$STUDYID, ds$PATNUM), "participants.\n"
)


View(ds)
