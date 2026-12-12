-- BACKFILL: a year of nightly `dbt snapshot` runs, compressed into one query.
-- Rebuilds dev.snapshots.job_postings_snapshot at DAILY grain from staging's
-- full scrape log, then `dbt snapshot` takes over as if it had run all along.
-- Paste into the Databricks SQL editor and run once.
-- (How it works, line by line = the advanced-snapshots supporter deep-dive.)

CREATE OR REPLACE TABLE dev.snapshots.job_postings_snapshot AS
WITH deduped AS (
    -- one row per job per scrape day (mirrors the snapshot input's pick)
    SELECT *
    FROM dev.staging.stg_job_postings
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY job_id, search_date
        ORDER BY search_time DESC
    ) = 1
),

sigged AS (
    -- one fingerprint per row over the check_cols in snapshots.yml (keep in sync)
    SELECT *,
        MD5(CONCAT_WS('||',
            COALESCE(job_title, '~'), COALESCE(company_name, '~'),
            COALESCE(job_location, '~'), COALESCE(source_platform, '~'),
            COALESCE(job_schedule_type, '~'),
            COALESCE(CAST(job_work_from_home AS STRING), '~'),
            COALESCE(job_salary, '~')
        )) AS _sig
    FROM deduped
),

versions AS (
    -- keep a row only when the fingerprint differs from the previous scrape
    SELECT *
    FROM (
        SELECT *,
            LAG(_sig) OVER (PARTITION BY job_id ORDER BY search_time) AS _prev_sig
        FROM sigged
    )
    WHERE _prev_sig IS NULL OR _sig != _prev_sig
)

SELECT
    * EXCEPT (_sig, _prev_sig),
    MD5(CONCAT(job_id, '|', CAST(search_time AS STRING))) AS dbt_scd_id,
    search_time AS dbt_updated_at,
    search_time AS dbt_valid_from,
    LEAD(search_time) OVER (PARTITION BY job_id ORDER BY search_time) AS dbt_valid_to
FROM versions
