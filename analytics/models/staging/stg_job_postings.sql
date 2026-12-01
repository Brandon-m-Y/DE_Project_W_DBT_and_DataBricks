WITH source AS (
    SELECT *
    FROM {{ source('jobs', 'raw_job_postings') }}
    WHERE error IS NOT TRUE
      -- ~0.9% of real postings have no job_id; they can't join to skills
      -- or be tracked across scrape days, so drop them here.
      AND job_id IS NOT NULL
),

cleaned AS (
SELECT
    job_id,
    job_title,
    TRIM(company_name) AS company_name,
    job_location,
    REGEXP_REPLACE(job_via, '^via ', '') AS source_platform,
    job_posted_at,
    job_schedule_type,
    job_work_from_home,
    job_detected_extensions_raw,
    search_time,
    search_date,
    search_term,
    search_location,
    job_salary,
    -- lower bound: the number before the en-dash, times its K, M, or B suffix
    {{parse_salary('min')}} AS salary_min,
    -- upper bound: the same parse on the LAST segment, so a single value is its own range
    {{parse_salary('max')}} AS salary_max,
    -- midpoint of the range; equals the value itself when only one is given
    ROUND(({{parse_salary('min')}} + {{parse_salary('max')}}) / 2, 2) AS salary_avg,
    -- pay period, read off the end of the text: 'a year', 'an hour'
    NULLIF(REGEXP_EXTRACT(job_salary, 'an? (year|hour|month|day|week)$', 1), '') AS salary_period,
    -- currency marker; a salaried row with no marker is stamped USD on purpose
    CASE
        WHEN job_salary IS NOT NULL
        THEN COALESCE(NULLIF(TRIM(REGEXP_EXTRACT(job_salary, '^([^0-9]+)', 1)), ''), 'USD')
    END AS salary_currency

FROM source
)

SELECT *
FROM cleaned;
   
