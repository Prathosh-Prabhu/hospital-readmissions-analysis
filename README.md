# US Hospital Readmission Analysis: Quality, Penalties, and Healthcare Inequality (2021-2024)

## Overview
This project analyzes hospital readmission rates across 2,428 US hospitals using official CMS (Centers for Medicare and Medicaid Services) data. A hospital readmission occurs when a patient is discharged and returns within 30 days — high readmission rates indicate poor care quality and result in direct financial penalties from the US government. This analysis investigates what drives readmission rates, which hospitals and states are most penalized, and where healthcare inequality is measurable in the data.

## Tools Used
- **SQL (SQLite)**: Data profiling, cleaning, joining CMS datasets, and analysis queries (CTEs, window functions, conditional aggregation)
- **Python (Jupyter Notebook)**: Exploratory analysis, OLS regression, Random Forest, K Means clustering, SHAP values, penalty estimation
- **Pandas, NumPy, Matplotlib, Statsmodels, Scikit-learn, SHAP**: Core analysis libraries
- **Tableau**:  Interactive dashboard

## Data Sources
All data sourced directly from the CMS Provider Data Catalog (data.cms.gov):
- **FY2026 Hospital Readmissions Reduction Program**: readmission rates by hospital and condition
- **Hospital General Information**: hospital characteristics including ownership, star rating, location
- **Complications and Deaths**: additional quality metrics (explored; not used in the final dataset)

Performance period: July 2021 to June 2024 (3-year rolling window)
FY2026 penalties applied based on this performance window

After cleaning and joining: 7,968 records across 2,428 hospitals in 51 states

## Data Cleaning (SQL)
See [`sql/01_cleaning.sql`](sql/01_cleaning.sql).
- Profiled the raw data: 18,330 hospital-condition rows across 3,055 hospitals
- Joined the Readmissions and General Information datasets on Facility ID
- Removed records with suppressed excess ratios or discharge counts, and readmission counts CMS reports as "Too Few to Report"
- Filtered to hospitals with an available star rating (2,250 of 5,432 hospitals are "Not Available")
- Cast numeric columns from text to appropriate data types
- Validated the output: row and hospital counts, no nulls in key metrics, no duplicate hospital-condition pairs
- Exported the clean dataset for Python analysis

## SQL Analysis
[`sql/02_analysis.sql`](sql/02_analysis.sql) reproduces the key findings below in SQL: penalty rate and estimated cost (CTEs), state penalty ranking (`RANK()`), star rating vs readmissions, region-by-condition pivot (conditional aggregation), Hip/Knee volume buckets, NYC borough comparison, Massachusetts best and worst hospitals (`ROW_NUMBER()`), and the top 10 most-penalized hospitals.

### Reproduce
1. Download the FY2026 Hospital Readmissions Reduction Program and Hospital General Information CSVs from [data.cms.gov](https://data.cms.gov/provider-data/) into `data/raw/`
2. Run `python sql/build_database.py` to load the raw CSVs into `hospital_readmissions.db`, run both SQL scripts, and print every result

## Key Findings

### 1. 58% of US Hospitals Are Being Financially Penalized
1,412 of 2,428 hospitals (58%) have excess readmission ratios above 1.0, meaning they perform worse than the national benchmark. CMS reduces Medicare payments by up to 3% for these hospitals. Total estimated national penalties: ~$459.8 million annually. Star rating tracks penalty risk closely: 79% of 1-star hospitals are penalized vs 33% of 5-star hospitals.

### 2. Florida Bears the Highest Penalty Burden
Florida hospitals face an estimated $50.5 million in total Medicare penalties, the highest of any state. Massachusetts hospitals face the highest penalty per hospital ($619,000 average) despite the state's reputation for healthcare quality. Even 5-star rated hospitals are not immune, Northwestern Medicine McHenry faces an estimated $1.4 million penalty.

### 3. Healthcare Inequality Is Measurable in Readmission Data
Across hospital-condition records, 88% of Brooklyn's are penalized (excess ratio above 1.0) compared to 34% of Manhattan's. Averaged per hospital, Brooklyn's excess ratio is 1.065 (9 hospitals) vs Manhattan's 0.961 (9 hospitals), and Brooklyn's average star rating is 1.6 vs Manhattan's 3.9. Samples are small (2 to 9 hospitals per borough), so treat borough gaps as descriptive. The West is the only US region performing better than the national average (0.998), while the Southeast and Northeast consistently underperform.

### 4. Massachusetts Reputation vs Reality
Massachusetts performs worst among all states for 4 of 6 conditions tracked. However this is driven entirely by suburban community hospitals, Massachusetts General Hospital (0.919) and Brigham and Women's (0.981) actually perform well. The state average masks significant internal variation between world class Boston hospitals and struggling community hospitals.

### 5. Hip/Knee Replacement Is Volume-Sensitive
Hip/Knee excess readmission ratios fall steadily as hospital volume rises: 1.10 for medium hospitals (179), 0.87 for large (35) and 0.75 for very large (11). Small hospitals average 1.41, but that bucket has only 3 hospitals, so it is not reliable on its own. The consistent downward trend across the larger buckets suggests orthopedic surgery outcomes improve with hospital volume and specialization.

### 6. Regional Variation Is Condition-Specific
The Southeast performs worst for Hip/Knee replacement (1.093) and Heart Bypass (1.048) but the pattern shifts for Heart Failure where regional differences narrow. Hospital quality problems are not uniform across all care types — regions have specific weaknesses in specific conditions.

## Machine Learning Analysis

### OLS Regression
- R-squared: 0.118
- Each additional star rating reduces excess readmission ratio by 2.1% (p < 0.001)
- Larger hospitals perform slightly better (p < 0.001)

### Random Forest Regressor (hospital characteristics only)
- Test R-squared: 0.119 on held-out hospitals, about the same as OLS. The extra flexibility of a non-linear model adds little, so the relationships are mostly linear
- Star rating (50%) and number of discharges (30%) are the top predictors of readmission ratio
- Leakage fix: an earlier version reported R-squared 0.188 because it included the number of readmissions, which is a direct input to the excess ratio. The train/test split is now grouped by hospital, so no hospital appears in both sets

### Classification Model (penalized vs not penalized)
- Accuracy: 62% vs a 52% baseline (always predicting the majority class)
- ROC-AUC: 0.69
- Star rating (42%) and hospital size (36%) are the strongest predictors of penalty likelihood
- Uses the same leakage fixes as the regressor (earlier version: 65% accuracy, 0.73 AUC)

### K-Means Clustering (4 hospital archetypes)
- Cluster 1: High-rated good performers (avg ratio 0.978, avg rating 3.9), largest group, 945 hospitals
- Cluster 2: Low-rated poor performers (avg ratio 1.042, avg rating 2.3), 921 hospitals
- Cluster 3: Large hospitals (avg 2,854 discharges) performing slightly better than average
- Cluster 4: Mid-rated average performers

### Penalty Prediction Model
- Predicts each hospital's estimated penalty using only characteristics known before readmission results are published: star rating, discharge volume, ownership, state, and emergency services
- 5-fold cross-validated R-squared: 0.42 (baseline of predicting the mean: 0.00) across all 2,428 hospitals
- Hospital size dominates (73% importance), followed by star rating (19%). Without size, R-squared drops to 0.04: a large hospital with a slightly high ratio faces far larger penalties than a small hospital with a terrible ratio
- Leakage fix: an earlier version reached R-squared 0.957 by including the excess readmission ratio and readmission counts as features. Since the penalty is calculated from the ratio and discharges, that model was just relearning the CMS formula. It was also trained only on penalized hospitals, which filters on the outcome

### SHAP Values
- Star rating is the dominant driver, shifting the predicted excess ratio by about 0.019 on average, nearly 3x discharge volume (0.007)
- Condition type (0.002) and state (0.002) have small but real effects
- Ownership type and emergency services are negligible at the individual prediction level

## Limitations
- Penalty estimates assume ~$13,000 average Medicare payment per discharge, actual payments vary significantly by procedure and patient complexity
- Data covers July 2021 to June 2024, may not reflect most recent hospital performance changes
- Analysis is at the hospital level, patient-level factors (age, comorbidities, insurance type) are not available in this dataset
- Geographic inequality findings may partially reflect patient population differences rather than care quality differences

## Interactive Dashboard
[US Hospital Readmission Analysis — Tableau Public](https://public.tableau.com/app/profile/prathosh.selluka/viz/USHospitalReadmissionAnalysis-revised/Dashboard1)

The dashboard includes:
- A state map of the excess readmission ratio, on a diverging scale centered at 1.0
- The top 20 states by estimated penalties
- % of hospitals penalized by star rating
- An NYC borough comparison
- A region × condition heatmap
- Hip/Knee ratios by hospital size, with the number of hospitals in each group

## Project Structure
```
hospital-readmissions/
├── sql/
│   ├── 01_cleaning.sql                    # Profile, clean, join, validate raw CMS data
│   ├── 02_analysis.sql                    # Key findings computed in SQL
│   └── build_database.py                  # Loads raw CSVs and runs both scripts
├── hospital_readmissions_analysis.ipynb   # Main analysis notebook
├── clean_hospital_data.csv                # Cleaned joined dataset from SQL
├── tableau_state_summary.csv             # State level summary for map
├── tableau_star_summary.csv              # Star rating analysis
├── tableau_top_penalized.csv             # Top 20 penalized hospitals
├── tableau_region_condition.csv          # Regional condition heatmap data
├── tableau_size_analysis.csv             # Hospital size analysis
├── tableau_nyc_hospitals.csv             # NYC borough comparison
├── tableau_clusters.csv                  # K-Means cluster assignments
├── tableau_size_condition.csv            # Condition by hospital size
└── README.md
```
