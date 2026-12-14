# Question 3 | Adverse Event Visualisations
# Last Updated: 14/12/2026
# Author: Natalie Marryatt
# Run from the repository root with Rscript question_3_tlg/02_create_visualizations.R.

## Download Libraries and Data ======
suppressPackageStartupMessages(library(dplyr))
suppressPackageStartupMessages(library(ggplot2))

adae <- pharmaverseadam::adae

## Prepare AE Severity Data ======
severity_levels <- c("MILD", "MODERATE", "SEVERE")

# The sample plot counts all safety-population AE records, including pre-treatment AEs
severity_events <- adae %>%
  filter(SAFFL == "Y") %>%
  select(STUDYID, USUBJID, AESEQ, ACTARM, AESEV)

# Stop before plotting if an AE key is missing or duplicated,
# the treatment arm is missing or blank, or the severity is invalid.
stopifnot(
  "Each AE record must have a unique key" =
    !anyNA(severity_events[c("STUDYID", "USUBJID", "AESEQ")]) &&
    anyDuplicated(severity_events[c("STUDYID", "USUBJID", "AESEQ")]) == 0L,
  "Every AE record must have an actual arm and a recognised severity" =
    all(!is.na(severity_events$ACTARM) & nzchar(trimws(severity_events$ACTARM))) 
  && all(severity_events$AESEV %in% severity_levels)
)

# Summarise AE counts and percentages by severity within treatment arms
severity_summary <- severity_events %>%
  mutate(AESEV = factor(AESEV, levels = severity_levels)) %>%
  gtsummary::tbl_summary(
    by = ACTARM,
    include = AESEV,
    type = AESEV ~ "categorical",
    statistic = AESEV ~ "{n} ({p}%)",
    digits = AESEV ~ c(0, 1),
    percent = "column"
  )

# Extract the unrounded count, arm total, and proportion from gtsummary.
severity_distribution <- gtsummary::gather_ard(severity_summary)$tbl_summary %>%
  as_tibble() %>%
  filter(group1 == "ACTARM", variable == "AESEV", stat_name %in% c("n", "N", "p")) %>%
  select(ACTARM = group1_level, AESEV = variable_level, stat_name, stat) %>%
  tidyr::unnest(c(ACTARM, AESEV, stat)) %>%
  # Put the three statistics in separate columns for each arm and severity.
  tidyr::pivot_wider(names_from = stat_name, values_from = stat) %>%
  transmute(
    ACTARM,
    AESEV = factor(AESEV, levels = severity_levels),
    event_count = as.integer(n),
    arm_event_total = as.integer(N),
    percent = 100 * p
  ) %>%
  arrange(ACTARM, AESEV)

# review severity distribution
stopifnot(
  "The severity distribution must account for every included AE record" =
    sum(severity_distribution$event_count) == nrow(severity_events)
)

print(severity_distribution, n = Inf)

## Plot AE Severity by Treatment ======
# Use Roche Blue with lighter and darker shades for severity levels
severity_colours <- c(MILD = "#BDE3FF",
                      MODERATE = "#0B41CD", 
                      SEVERE = "#022366")

label_colours <- c(MILD = "#022366", 
                   MODERATE = "#FFFFFF",
                   SEVERE = "#FFFFFF")

arm_totals <- severity_distribution %>% 
  distinct(ACTARM, arm_event_total)

arm_labels <- setNames(
  sprintf("%s (n = %d)", arm_totals$ACTARM, arm_totals$arm_event_total),
  arm_totals$ACTARM
)

severity_plot <- ggplot(
  severity_distribution,
  aes(x = ACTARM, y = event_count, fill = AESEV, group = AESEV)
) +
  geom_col(width = 0.62, colour = "white", linewidth = 0.3) +
  geom_text(
    aes(
      label = if_else(AESEV != "SEVERE" & event_count > 0L, 
                      as.character(event_count), ""),
      colour = AESEV
    ),
    position = position_stack(vjust = 0.5),
    fontface = "bold", size = 3, show.legend = FALSE
  ) +
  # Label the short severe segments beside each bar.
  geom_text(
    data = filter(severity_distribution, AESEV == "SEVERE", event_count > 0L),
    aes(x = ACTARM, y = event_count / 2, label = event_count),
    inherit.aes = FALSE, nudge_x = 0.34, hjust = 0,
    colour = "#022366", fontface = "bold", size = 3
  ) +
  scale_fill_manual(
    values = severity_colours, breaks = severity_levels,
    labels = c("Mild", "Moderate", "Severe"),
    guide = guide_legend(ncol = 1)
  ) +
  scale_colour_manual(values = label_colours) +
  scale_x_discrete(labels = arm_labels) +
  scale_y_continuous(
    limits = c(0, 500), breaks = seq(0, 500, by = 100),
    expand = expansion(mult = c(0.025, 0))
  ) +
  labs(
    title = "AE Severity Distribution by Treatment",
    x = "Treatment arm", y = "Count of AEs", fill = "Severity"
  ) +
  theme_minimal(base_size = 12) +
  theme(
    plot.title.position = "plot",
    plot.title = element_text(
      colour = "#022366", face = "bold", size = 20, hjust = 0.5,
      margin = margin(b = 14)
    ),
    axis.text.x = element_text(colour = "#022366", 
                               face = "bold", 
                               size = 10,
                               margin = margin(t = 7)),
    axis.text.y = element_text(colour = "#45546B"),
    axis.title.x = element_text(margin = margin(t = 8)),
    panel.grid.major.y = element_line(colour = "#E1E7F0", linewidth = 0.35),
    panel.grid.major.x = element_blank(),
    panel.grid.minor = element_blank(),
    legend.position = "right",
    legend.title = element_text(face = "bold"),
    plot.margin = margin(20, 24, 18, 20)
  )

severity_plot_path <- "question_3_tlg/ae_severity_distribution.png"
ggsave(severity_plot_path, plot = severity_plot, width = 10, height = 6, dpi = 300, bg = "white")
cat("Created", severity_plot_path, "\n")

## Derive Incidence for the Top 10 AEs ======
# Use the full safety population as the denominator to retain
# participants without recorded AEs, consistent with safety reporting.
# Count each participant once per AE term.
safety_subjects <- pharmaverseadam::adsl %>%
  filter(SAFFL == "Y") %>%
  select(STUDYID, USUBJID)

safety_n <- nrow(safety_subjects)
stopifnot(
  "The safety denominator must contain unique, nonmissing participant keys" =
    safety_n > 0L && !anyNA(safety_subjects) && anyDuplicated(safety_subjects) == 0L
)

participant_aes <- adae %>%
  semi_join(safety_subjects, by = c("STUDYID", "USUBJID")) %>%
  filter(!is.na(AETERM), nzchar(trimws(AETERM))) %>%
  distinct(STUDYID, USUBJID, AETERM)

# select top 10 AE
top_ae_counts <- participant_aes %>%
  count(AETERM, name = "participants") %>%
  arrange(desc(participants), AETERM) %>%
  slice_head(n = 10)

# Use a two-sided exact binomial interval for each participant proportion.
incidence_ci <- vapply(
  top_ae_counts$participants,
  function(n) stats::binom.test(n, safety_n, conf.level = 0.95)$conf.int,
  numeric(2)
)

# prepare AE incidence and CI
top_ae_incidence <- top_ae_counts %>%
  mutate(
    incidence = participants / safety_n,
    lower = incidence_ci[1, ],
    upper = incidence_ci[2, ]
  )

stopifnot(
  "Incidence estimates must be within their confidence intervals" =
    all(with(top_ae_incidence, 0 <= lower & 
               lower <= incidence & 
               incidence <= upper & 
               upper <= 1))
)

cat(sprintf("Incidence denominator: %d safety participants\n", safety_n))
print(top_ae_incidence, n = Inf)

## Plot the Top 10 AEs ======
top_ae_plot <- ggplot(
  top_ae_incidence,
  aes(x = incidence, y = factor(AETERM, levels = rev(AETERM)))
) +
  geom_errorbar(
    aes(xmin = lower, xmax = upper), orientation = "y",
    width = 0.20, linewidth = 0.6, colour = "#0B41CD"
  ) +
  geom_point(colour = "#022366", size = 3) +
  scale_x_continuous(
    breaks = seq(0, 1, by = 0.05),
    labels = scales::label_percent(),
    limits = c(0, NA),
    expand = expansion(mult = c(0, 0.07))
  ) +
  labs(
    title = "Top 10 Most Frequent Adverse Events",
    subtitle = sprintf("Safety population (n = %d) | 
                       95%% Clopper–Pearson confidence intervals", safety_n),
    x = "Percentage of patients (%)", y = NULL
  ) +
  theme_minimal(base_size = 12) +
  theme(
    plot.title.position = "plot",
    plot.title = element_text(colour = "#022366", 
                              face = "bold", 
                              size = 20, 
                              hjust = 0.5),
    plot.subtitle = element_text(colour = "#45546B", 
                                 hjust = 0.5, 
                                 margin = margin(b = 14)),
    axis.text.y = element_text(colour = "#022366",
                               size = 9,
                               margin = margin(r = 7)),
    axis.text.x = element_text(colour = "#45546B"),
    axis.title.x = element_text(margin = margin(t = 8)),
    panel.grid.major.x = element_line(colour = "#E1E7F0", 
                                      linewidth = 0.35),
    panel.grid.major.y = element_line(colour = "#EDF1F6", 
                                      linewidth = 0.35),
    panel.grid.minor = element_blank(),
    plot.margin = margin(20, 24, 18, 20)
  )

top_ae_plot_path <- "question_3_tlg/top_10_ae_incidence.png"
ggsave(top_ae_plot_path, plot = top_ae_plot, width = 10, height = 6, dpi = 300, bg = "white")
cat("Created", top_ae_plot_path, "\n")

## Run Submission Checks ======
if (sys.nframe() == 0L) {
  source("question_3_tlg/tests/run_tests.R")
  run_q3_tests()
}
