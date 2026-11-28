{% macro parse_salary(part) -%}

    {#- en dash (U+2013), the range separator in the source data - not a plain hyphen -#}
    {%- set dash = '–' -%}

    {%- if part == 'min' -%}
        {%- set segment = "SPLIT(job_salary, '" ~ dash ~ "')[0]" -%}

    {%- else -%}

        {%- set segment = "ELEMENT_AT(SPLIT(job_salary, '" ~ dash ~ "'), -1)" -%}
    {%- endif -%}

     TRY_CAST(REPLACE(REGEXP_EXTRACT({{ segment }}, '([0-9][0-9,.]*)', 1), ',', '') AS DECIMAL(15, 2))
            * CASE UPPER(REGEXP_EXTRACT({{ segment }}, '[0-9][0-9,.]*([KkMmBb])', 1))
                WHEN 'K' THEN 1000
                WHEN 'M' THEN 1000000
                WHEN 'B' THEN 1000000000
                ELSE 1
              END
              
{%- endmacro %}