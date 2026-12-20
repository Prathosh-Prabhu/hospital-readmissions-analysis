-- =====================================================================
-- 02_analysis.sql
-- Key findings from the README, computed in SQL.
-- Engine: SQLite (3.25+ for window functions)
-- Input: clean_hospital_data (built by 01_cleaning.sql)
--
-- Note: CMS penalizes when excess_ratio > 1.0. Penalty $ estimates use
-- min((ratio - 1) * 3, 3%) x discharges x ~$13,000 avg Medicare payment.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. What share of hospitals are penalized, and what is the total cost?
-- ---------------------------------------------------------------------
WITH hospital AS (
    SELECT
        "Facility ID",
        AVG(excess_ratio)   AS avg_excess_ratio,
        SUM(num_discharges) AS total_discharges
    FROM clean_hospital_data
    GROUP BY "Facility ID"
),
penalty AS (
    SELECT
        *,
        CASE WHEN avg_excess_ratio > 1
             THEN MIN((avg_excess_ratio - 1) * 3, 0.03)
             ELSE 0 END AS penalty_pct
    FROM hospital
)
SELECT
    COUNT(*)                                                   AS hospitals,
    SUM(penalty_pct > 0)                                       AS penalized,
    ROUND(100.0 * SUM(penalty_pct > 0) / COUNT(*), 1)          AS pct_penalized,
    ROUND(SUM(penalty_pct * total_discharges * 13000) / 1e6, 1) AS est_penalty_musd
FROM penalty;


-- ---------------------------------------------------------------------
-- Q2. Which states carry the largest penalty burden?
-- ---------------------------------------------------------------------
WITH hospital AS (
    SELECT
        "Facility ID", State,
        AVG(excess_ratio)   AS avg_excess_ratio,
        SUM(num_discharges) AS total_discharges
    FROM clean_hospital_data
    GROUP BY "Facility ID", State
),
penalty AS (
    SELECT
        *,
        CASE WHEN avg_excess_ratio > 1
             THEN MIN((avg_excess_ratio - 1) * 3, 0.03) * total_discharges * 13000
             ELSE 0 END AS est_penalty_usd
    FROM hospital
)
SELECT
    State,
    COUNT(*)                                      AS hospitals,
    ROUND(SUM(est_penalty_usd) / 1e6, 1)          AS total_penalty_musd,
    SUM(est_penalty_usd > 0)                      AS penalized,
    ROUND(AVG(NULLIF(est_penalty_usd, 0)) / 1e3)  AS avg_penalty_per_penalized_kusd,
    RANK() OVER (ORDER BY SUM(est_penalty_usd) DESC) AS burden_rank
FROM penalty
GROUP BY State
ORDER BY burden_rank
LIMIT 10;


-- ---------------------------------------------------------------------
-- Q3. Does star rating predict readmission performance?
-- ---------------------------------------------------------------------
SELECT
    "Hospital overall rating"                          AS star_rating,
    COUNT(DISTINCT "Facility ID")                      AS hospitals,
    ROUND(AVG(excess_ratio), 4)                        AS avg_excess_ratio,
    ROUND(100.0 * AVG(excess_ratio > 1), 1)            AS pct_penalized
FROM clean_hospital_data
GROUP BY star_rating
ORDER BY star_rating;


-- ---------------------------------------------------------------------
-- Q4. Regional performance by condition
-- ---------------------------------------------------------------------
WITH regional AS (
    SELECT
        CASE
            WHEN State IN ('CT','ME','MA','NH','NJ','NY','PA','RI','VT','DE','DC','MD') THEN 'Northeast'
            WHEN State IN ('AL','AR','FL','GA','KY','LA','MS','NC','SC','TN','VA','WV') THEN 'Southeast'
            WHEN State IN ('IL','IN','IA','KS','MI','MN','MO','NE','ND','OH','SD','WI') THEN 'Midwest'
            WHEN State IN ('AZ','NM','OK','TX')                                         THEN 'Southwest'
            WHEN State IN ('AK','CA','CO','HI','ID','MT','NV','OR','UT','WA','WY')      THEN 'West'
            ELSE 'Other'
        END AS region,
        "Measure Name",
        excess_ratio
    FROM clean_hospital_data
)
SELECT
    region,
    ROUND(AVG(excess_ratio), 4)                                                     AS all_conditions,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-AMI-HRRP'      THEN excess_ratio END), 3) AS heart_attack,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-CABG-HRRP'     THEN excess_ratio END), 3) AS heart_bypass,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-COPD-HRRP'     THEN excess_ratio END), 3) AS copd,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-HF-HRRP'       THEN excess_ratio END), 3) AS heart_failure,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-HIP-KNEE-HRRP' THEN excess_ratio END), 3) AS hip_knee,
    ROUND(AVG(CASE WHEN "Measure Name" = 'READM-30-PN-HRRP'       THEN excess_ratio END), 3) AS pneumonia
FROM regional
GROUP BY region
ORDER BY all_conditions;


-- ---------------------------------------------------------------------
-- Q5. Is Hip/Knee replacement volume-sensitive?
-- ---------------------------------------------------------------------
SELECT
    CASE
        WHEN num_discharges <= 100  THEN '1. Small (<100)'
        WHEN num_discharges <= 500  THEN '2. Medium (100-500)'
        WHEN num_discharges <= 1000 THEN '3. Large (500-1000)'
        ELSE                             '4. Very Large (1000+)'
    END                                       AS hospital_size,
    COUNT(*)                                  AS hospitals,
    ROUND(AVG(excess_ratio), 3)               AS avg_excess_ratio
FROM clean_hospital_data
WHERE "Measure Name" = 'READM-30-HIP-KNEE-HRRP'
GROUP BY hospital_size
ORDER BY hospital_size;


-- ---------------------------------------------------------------------
-- Q6. NYC borough inequality (Brooklyn vs Manhattan)
-- ---------------------------------------------------------------------
SELECT
    CASE "City/Town" WHEN 'NEW YORK' THEN 'MANHATTAN' ELSE "City/Town" END AS borough,
    COUNT(DISTINCT "Facility ID")              AS hospitals,
    ROUND(AVG("Hospital overall rating"), 2)   AS avg_star_rating,
    ROUND(AVG(excess_ratio), 3)                AS avg_excess_ratio,
    ROUND(100.0 * AVG(excess_ratio > 1), 1)    AS pct_penalized
FROM clean_hospital_data
WHERE State = 'NY'
  AND "City/Town" IN ('BROOKLYN','BRONX','NEW YORK','QUEENS','STATEN ISLAND')
GROUP BY borough
ORDER BY avg_excess_ratio DESC;


-- ---------------------------------------------------------------------
-- Q7. Massachusetts: best vs worst hospitals within the state
-- ---------------------------------------------------------------------
WITH ma AS (
    SELECT
        "Facility Name",
        "City/Town",
        ROUND(AVG(excess_ratio), 3)  AS avg_excess_ratio,
        SUM(num_discharges)          AS total_discharges
    FROM clean_hospital_data
    WHERE State = 'MA'
    GROUP BY "Facility Name", "City/Town"
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (ORDER BY avg_excess_ratio ASC)  AS best_rank,
        ROW_NUMBER() OVER (ORDER BY avg_excess_ratio DESC) AS worst_rank
    FROM ma
)
SELECT
    CASE WHEN best_rank <= 5 THEN 'Best 5' ELSE 'Worst 5' END AS grp,
    "Facility Name", "City/Town", avg_excess_ratio, total_discharges
FROM ranked
WHERE best_rank <= 5 OR worst_rank <= 5
ORDER BY avg_excess_ratio;


-- ---------------------------------------------------------------------
-- Q8. Top 10 most-penalized hospitals nationally
-- ---------------------------------------------------------------------
WITH hospital AS (
    SELECT
        "Facility ID", "Facility Name", State,
        "Hospital overall rating"   AS star_rating,
        AVG(excess_ratio)           AS avg_excess_ratio,
        SUM(num_discharges)         AS total_discharges
    FROM clean_hospital_data
    GROUP BY "Facility ID", "Facility Name", State, star_rating
)
SELECT
    "Facility Name", State, star_rating,
    ROUND(avg_excess_ratio, 3) AS avg_excess_ratio,
    total_discharges,
    ROUND(MIN((avg_excess_ratio - 1) * 3, 0.03) * total_discharges * 13000) AS est_penalty_usd
FROM hospital
WHERE avg_excess_ratio > 1
ORDER BY est_penalty_usd DESC
LIMIT 10;
