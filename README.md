# Predicting adverse events in FDA medical device reports

When a medical device report reaches the FDA, is it about real harm to a patient, or only a product fault? This project uses 60,000 device reports to find what separates the two, and builds an interpretable model to flag likely adverse events.

**Tools:** R (dplyr, ggplot2, caret, pROC, car)
**Methods:** data cleaning, hypothesis testing, feature engineering, logistic regression, ROC analysis

## Key results

- The best model (Model 2) reached an **AUC of 0.862** on data it had never seen.
- It missed **1,305** adverse events in the test set. The simpler baseline missed **1,869**.
- **56.4%** of single-use device reports were adverse events, compared with **3.1%** for reusable devices. This was the strongest link in the study (Cramér's V = 0.568).
- FDA device class showed almost no link with adverse events (Spearman's rho = 0.005, p = 0.190).

![Adverse event rates](figures/adverse_event_rates.png)

## The data

The data is an extract of cardiovascular device reports from [MAUDE](https://www.accessdata.fda.gov/scripts/cdrh/cfdocs/cfmaude/search.cfm), the FDA's public database of medical device reports. It has 60,000 records, and 33.3% are adverse events.

The extract was prepared for a university module, so it is not included here. See [data/README.md](data/README.md) for the columns the script needs.

## What I did

1. **Cleaned the data.** I turned unclear codes such as `*` and `UNKNOWN` into missing values. I merged rare device operators into one "OTHER" group, so those rows were kept.
2. **Tested eight hypotheses.** I used chi-squared tests for categories and Spearman correlation for ordered variables. Seven of the eight were statistically significant.
3. **Compared three logistic regressions.** Each one adds variables to the one before. I used a stratified 70/30 split: 29,942 training and 12,831 test records.

| Model | Accuracy | Sensitivity | Specificity | AUC | Missed adverse events |
|---|---|---|---|---|---|
| 1. Reporter and device | 76.3% | 61.8% | 85.3% | 0.832 | 1,869 |
| **2. + complexity (chosen)** | **79.8%** | **73.3%** | **83.7%** | **0.862** | **1,305** |
| 3. + risk score | 79.8% | 73.3% | 83.8% | 0.861 | 1,307 |

I chose Model 2. Model 3 adds a risk score that I built from two variables already in the model. It gave no better predictions and caused strong collinearity (adjusted GVIF = 20.2).

![ROC curves](figures/roc_curves.png)

## Limitations

- These are links, not causes. A higher rate can reflect the type of device or who reports it.
- MAUDE relies on people sending reports, so many events may be missing. The rates here are shares of reports, not the risk of using a device.
- Rows with missing values were dropped for modelling, which left 42,773 of the 60,000 records.
- All results use a 0.5 cut-off. A real safety team might choose a lower one to miss fewer events.

## Run it

```r
install.packages(c("dplyr", "readr", "ggplot2", "scales", "caret", "pROC", "car"))
```

```bash
Rscript R/analysis.R path/to/data.csv
```

The script saves its tables in `results/` and its charts in `figures/`.

## About this project

I completed this as individual coursework for Statistics for Business, part of my MSc Business Analytics at Queen's University Belfast (2026). I later tidied the code for this repository and used a new random seed, so model results differ slightly from my submitted report.

**AI use:** For the coursework, I used ChatGPT for the structure of two tables and one chart layout, and Claude to rewrite comments and structure the code. I used Claude again to tidy the code and draft this README.
