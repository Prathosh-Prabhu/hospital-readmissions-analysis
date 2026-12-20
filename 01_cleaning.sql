-- =====================================================================
-- 01_cleaning.sql
-- Builds clean_hospital_data from raw CMS Provider Data Catalog files.
-- Engine: SQLite
--
-- Prerequisite: import the raw CSVs (data.cms.gov) as text tables:
--   FY_2026_Hospital_Readmissions_Reduction_Program_Hospital.csv -> hrrp_raw
--   Hospital_General_Information.csv                             -> hospital_info_raw
-- (DB Browser for SQLite: File > Import > Table from CSV file,
--  or run sql/build_database.py)
--
-- Output: 7,968 rows | 2,428 hospitals | 51 states | 6 conditions
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Profile the raw data
-- ---------------------------------------------------------------------

-- 18,330 hospital-condition rows across 3,055 hospitals
SELECT COUNT(*) AS rows, COUNT(DISTINCT "Facility ID") AS hospitals
FROM hrrp_raw;

-- Why rows get dropped: suppressed ratios and small-count suppression
SELECT
    "Excess Readmission Ratio" IS NULL                 AS missing_ratio,
    "Number of Readmissions" = 'Too Few to Report'     AS too_few_readmissions,
    "Number of Discharges" IS NULL                     AS missing_discharges,
    COUNT(*)                                           AS rows
FROM hrrp_raw
GROUP BY 1, 2, 3
ORDER BY rows DESC;

-- 2,250 of 5,432 hospitals have no star rating ('Not Available')
SELECT "Hospital overall rating", COUNT(*) AS hospitals
FROM hospital_info_raw
GROUP BY 1
ORDER BY 1;


-- ---------------------------------------------------------------------
-- 2. Build the clean, analysis-ready table
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean_hospital_data;

CREATE TABLE clean_hospital_data AS
SELECT
    CAST(h."Facility ID" AS INTEGER)               AS "Facility ID",
    -- hospital_info has the current name (HRRP uses the name at performance time)
    g."Facility Name",
    h."State",
    g."City/Town",
    g."Hospital Type",
    g."Hospital Ownership",
    CAST(g."Hospital overall rating" AS INTEGER)   AS "Hospital overall rating",
    g."Emergency Services",
    h."Measure Name",
    CAST(h."Excess Readmission Ratio"   AS REAL)    AS excess_ratio,
    CAST(h."Number of Discharges"       AS INTEGER) AS num_discharges,
    CAST(h."Number of Readmissions"     AS INTEGER) AS num_readmissions,
    CAST(h."Predicted Readmission Rate" AS REAL)    AS predicted_rate,
    CAST(h."Expected Readmission Rate"  AS REAL)    AS expected_rate
FROM hrrp_raw AS h
INNER JOIN hospital_info_raw AS g
    ON h."Facility ID" = g."Facility ID"
WHERE h."Excess Readmission Ratio" IS NOT NULL
  AND h."Number of Discharges" IS NOT NULL
  -- excludes 'Too Few to Report' (CMS suppresses counts under 11)
  AND h."Number of Readmissions" GLOB '[0-9]*'
  -- excludes 'Not Available' star ratings
  AND g."Hospital overall rating" GLOB '[1-5]'
ORDER BY h."State", CAST(h."Facility ID" AS INTEGER), h."Measure Name";


-- ---------------------------------------------------------------------
-- 3. Validate the output
-- ---------------------------------------------------------------------

-- Expect 7,968 rows, 2,428 hospitals, 51 states, 6 conditions
SELECT
    COUNT(*)                        AS rows,
    COUNT(DISTINCT "Facility ID")   AS hospitals,
    COUNT(DISTINCT State)           AS states,
    COUNT(DISTINCT "Measure Name")  AS conditions
FROM clean_hospital_data;

-- Expect zero nulls in key metrics
SELECT
    SUM(excess_ratio IS NULL)       AS null_ratio,
    SUM(num_discharges IS NULL)     AS null_discharges,
    SUM(num_readmissions IS NULL)   AS null_readmissions
FROM clean_hospital_data;

-- Expect no duplicate hospital-condition pairs
SELECT "Facility ID", "Measure Name", COUNT(*) AS n
FROM clean_hospital_data
GROUP BY 1, 2
HAVING n > 1;
