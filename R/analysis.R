# Predicting adverse events in FDA medical device reports (MAUDE)
#
# Run from the repository root:
#   Rscript R/analysis.R path/to/data.csv
#
# Steps: clean -> test 8 hypotheses -> fit 3 nested logistic regressions
#        -> evaluate on a held-out test set -> save tables and figures.

library(dplyr)
library(readr)
library(ggplot2)
library(caret)   # stratified split, confusion matrix
library(pROC)    # ROC and AUC
library(car)     # variance inflation factors

args <- commandArgs(trailingOnly = TRUE)
data_path <- if (length(args) > 0) args[1] else "data/maude_extract.csv"
if (!file.exists(data_path)) {
  stop("Data file not found: ", data_path, ". See data/README.md.")
}
SEED <- 42
dir.create("results", showWarnings = FALSE)
dir.create("figures", showWarnings = FALSE)

# ---- 1. Load and clean -------------------------------------------------------

df <- read_csv(data_path, show_col_types = FALSE)
cat("Records loaded:", nrow(df), "\n")

# Turn ambiguous codes into missing values
to_na <- function(x, codes) {
  x <- as.character(x)
  x[x %in% codes] <- NA
  x
}

# Merge levels with fewer than min_n records into "OTHER".
# This keeps the rows, where deleting rare categories would lose them.
collapse_rare <- function(x, min_n) {
  counts <- table(x)
  x[x %in% names(counts[counts < min_n])] <- "OTHER"
  x
}

df <- df %>%
  mutate(
    adverse_event_flag = factor(adverse_event_flag, levels = c("N", "Y")),

    # "U" is treated as an entry error for "I" (indeterminate)
    health_professional = to_na(health_professional, "*"),
    health_professional = factor(ifelse(health_professional == "U", "I",
                                        health_professional)),

    report_source_codestr = factor(report_source_codestr),

    device_operatorstr = to_na(device_operatorstr,
      c("U", "UNKNOWN", "INVALID DATA", "I", "0", "1")),
    device_operatorstr = factor(collapse_rare(device_operatorstr, 50)),

    single_use_flag        = factor(to_na(single_use_flag, c("*", "I"))),
    device_availabilitystr = factor(to_na(device_availabilitystr,
                                          c("I", "No answer provided"))),
    patient_problems       = factor(patient_problems),

    # Engineered feature: regulatory risk x operational complexity
    complexity_risk_score = device_class * event_location,

    device_class   = factor(device_class, ordered = TRUE),
    event_location = factor(event_location, ordered = TRUE)
  )

# event_typestr is never used as a predictor. It defines the outcome,
# so including it would leak the answer into the model.

# ---- 2. Hypothesis tests -----------------------------------------------------

outcome <- as.numeric(df$adverse_event_flag == "Y")

# Chi-squared test with Cramer's V as the effect size
test_categorical <- function(var) {
  tab  <- table(df[[var]], df$adverse_event_flag)
  test <- chisq.test(tab)
  v <- sqrt(unname(chisq.test(tab, correct = FALSE)$statistic) /
              (sum(tab) * (min(dim(tab)) - 1)))
  data.frame(variable = var, test = "Chi-squared",
             statistic = unname(test$statistic),
             effect_size = v, p_value = test$p.value)
}

# Spearman correlation for ordered variables
test_ordinal <- function(var) {
  test <- cor.test(as.numeric(df[[var]]), outcome,
                   method = "spearman", exact = FALSE)
  data.frame(variable = var, test = "Spearman",
             statistic = unname(test$estimate),
             effect_size = unname(test$estimate), p_value = test$p.value)
}

hypotheses <- bind_rows(
  test_categorical("health_professional"),
  test_categorical("device_operatorstr"),
  test_ordinal("device_class"),
  test_ordinal("event_location"),
  test_categorical("single_use_flag"),
  test_categorical("device_availabilitystr"),
  test_categorical("patient_problems"),
  test_ordinal("complexity_risk_score")
)
hypotheses <- cbind(hypothesis = paste0("H", 1:8), hypotheses)
print(hypotheses, digits = 3)
write_csv(hypotheses, "results/hypothesis_tests.csv")

# ---- 3. Train / test split ---------------------------------------------------

model_df <- df %>%
  select(adverse_event_flag, health_professional, report_source_codestr,
         device_operatorstr, single_use_flag, device_class, event_location,
         patient_problems, complexity_risk_score) %>%
  na.omit() %>%
  droplevels()

set.seed(SEED)
idx   <- createDataPartition(model_df$adverse_event_flag, p = 0.7, list = FALSE)
train <- model_df[idx, ]
test  <- model_df[-idx, ]
cat("Complete records:", nrow(model_df),
    "| train:", nrow(train), "| test:", nrow(test), "\n")

# ---- 4. Three nested logistic regressions ------------------------------------

f1 <- adverse_event_flag ~ health_professional + report_source_codestr +
  device_operatorstr + single_use_flag + device_class
f2 <- update(f1, . ~ . + event_location + patient_problems)
f3 <- update(f2, . ~ . + complexity_risk_score)

models <- lapply(list("Model 1: reporter and device" = f1,
                      "Model 2: + complexity"        = f2,
                      "Model 3: + risk score"        = f3),
                 glm, data = train, family = binomial)

print(anova(models[[1]], models[[2]], models[[3]], test = "Chisq"))
print(vif(models[[3]]))   # shows the collinearity caused by the risk score

# ---- 5. Evaluate on the test set ---------------------------------------------

rocs <- lapply(models, function(m)
  roc(test$adverse_event_flag, predict(m, test, type = "response"),
      levels = c("N", "Y"), direction = "<"))

evaluate <- function(name) {
  prob <- predict(models[[name]], test, type = "response")
  pred <- factor(ifelse(prob > 0.5, "Y", "N"), levels = c("N", "Y"))
  cm   <- confusionMatrix(pred, test$adverse_event_flag, positive = "Y")
  data.frame(model       = name,
             aic         = AIC(models[[name]]),
             accuracy    = unname(cm$overall["Accuracy"]),
             sensitivity = unname(cm$byClass["Sensitivity"]),
             specificity = unname(cm$byClass["Specificity"]),
             auc         = as.numeric(auc(rocs[[name]])),
             missed_adverse_events = cm$table["N", "Y"])
}
comparison <- bind_rows(lapply(names(models), evaluate))
print(comparison, digits = 4)
write_csv(comparison, "results/model_comparison.csv")

# ---- 6. Figures --------------------------------------------------------------

blue <- "#2a78d6"; orange <- "#eb6834"; ink <- "#0b0b0b"; muted <- "#52514e"

theme_set(theme_minimal(base_size = 13) +
  theme(panel.grid.minor = element_blank(),
        plot.title.position = "plot",
        plot.title = element_text(face = "bold", colour = ink),
        plot.subtitle = element_text(colour = muted),
        axis.text = element_text(colour = muted),
        axis.title = element_text(colour = muted),
        plot.background = element_rect(fill = "white", colour = NA)))

# Figure 1: adverse event rate by single-use status and complexity tier
rate_by <- function(var, group, labels) {
  df %>%
    filter(!is.na(.data[[var]])) %>%
    group_by(level = as.character(.data[[var]])) %>%
    summarise(rate = mean(adverse_event_flag == "Y"), .groups = "drop") %>%
    mutate(group = group, level = unname(labels[level]))
}
rates <- bind_rows(
  rate_by("single_use_flag", "Device type",
          c(Y = "Single-use", N = "Reusable")),
  rate_by("event_location", "Complexity tier",
          c("1" = "Tier 1 (lowest)", "2" = "Tier 2",
            "4" = "Tier 4", "5" = "Tier 5 (highest)"))
)
rates$level <- factor(rates$level, levels = rev(unique(c(
  "Single-use", "Reusable", "Tier 1 (lowest)", "Tier 2", "Tier 4",
  "Tier 5 (highest)"))))
rates$group <- factor(rates$group, levels = c("Device type", "Complexity tier"))

p1 <- ggplot(rates, aes(rate, level)) +
  geom_col(fill = blue, width = 0.6) +
  geom_text(aes(label = scales::percent(rate, 0.1)), hjust = -0.15,
            colour = ink, size = 4) +
  facet_grid(group ~ ., scales = "free_y", space = "free_y") +
  scale_x_continuous(labels = scales::percent, limits = c(0, 0.8),
                     expand = c(0, 0)) +
  labs(title = "Single-use device reports are more often adverse events",
       subtitle = "Share of reports that are adverse events, not product problems only",
       x = NULL, y = NULL) +
  theme(panel.grid.major.y = element_blank(),
        strip.text.y = element_text(angle = 0, hjust = 0, colour = muted))
ggsave("figures/adverse_event_rates.png", p1, width = 8.5, height = 4.6, dpi = 150)

# Figure 2: ROC curves for Models 1 and 2
curve <- function(i, label) data.frame(
  fpr = 1 - rocs[[i]]$specificities, tpr = rocs[[i]]$sensitivities,
  model = sprintf("%s (AUC %.3f)", label, auc(rocs[[i]])))
curves <- bind_rows(curve(1, "Model 1"), curve(2, "Model 2")) %>%
  arrange(model, fpr, tpr)

p2 <- ggplot(curves, aes(fpr, tpr, colour = model)) +
  geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = "#c3c2b7") +
  geom_line(linewidth = 1) +
  scale_colour_manual(values = c(orange, blue), name = NULL) +
  coord_equal() +
  labs(title = "Complexity variables improve the model",
       subtitle = "ROC curves on the held-out test set",
       x = "False positive rate", y = "True positive rate") +
  theme(legend.position = "bottom")
ggsave("figures/roc_curves.png", p2, width = 6, height = 6.4, dpi = 150)
