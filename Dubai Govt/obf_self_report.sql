-- OBF Self Report (CHEDS/KHDA OBF self report sheet, Annual).
-- One row per institution (OBEF Level I) or programme (OBEF Level P) and academic year, columns in the order of the
-- spec (seq 1 - 102).
-- Source: regulatory_obf_report (Regulatory settings > OBF report), unique per college + academic year + scope + programme.
--   scope INSTITUTION (programme_id = 0) -> OBEF Level 'I', Program Code empty;
--   scope PROGRAMME -> OBEF Level 'P', Program Code = programme code.
--   indicator_values JSON: [{code, denominator, numerator, collectionMethod}], amounts stored as strings; indicators that
--   were not filled are missing from the array and report NULL.
-- Results (x.y.R) are not stored, they are derived from the filled numerator / denominator (NULL when either is missing
--   or the denominator is 0):
--   percentage indicators (rates, (%)) -> ROUND(100 * N / D, 2), expected 0 - 100;
--   score (Out of 5), amount (AED), ratio and count (#) indicators -> ROUND(N / D, 2).  To Be Checked against OBF 10.
-- Institution Code = regulator institution code (college_regulatory_details), falls back to the university code.
-- Program Code = Digii programme code, to be mapped (KHDA Dict program master).
-- Academic Year coded <start year><end year>, e.g. 2025-26 -> 202526.
-- Filter: {{academic_year}} = Academic Year code from academic_period_filter.sql, e.g. 202526 (2025-26).
-- MySQL 8 (JSON_TABLE).
SELECT
    COALESCE(NULLIF(TRIM(crd.regulator_institution_code), ''),
             c.university_code)                                         AS `Institution Code`,              -- regulator institution code, falls back to the university code
    c.college_name                                                      AS `Institution Name`,
    r.acad_year_start * 100 + MOD(r.acad_year_end, 100)                 AS `Academic Year`,
    CASE r.scope WHEN 'INSTITUTION' THEN 'I' WHEN 'PROGRAMME' THEN 'P' END AS `OBEF Level`,
    CASE WHEN r.scope = 'PROGRAMME' THEN p.programme_code END           AS `Program Code`,                  -- Program code to be mapped (KHDA Dict)
    r.d_1_1                                                             AS `1.1.D`,                          -- Employment Rate (Denominator)
    r.n_1_1                                                             AS `1.1.N`,                          -- Employment Rate (Numerator)
    ROUND(100 * r.n_1_1 / NULLIF(r.d_1_1, 0), 2)                        AS `1.1.R`,                          -- Employment Rate (Results), 100 * N / D
    r.m_1_1                                                             AS `Mechanism of collecting the data (1.1)`,
    r.d_1_2                                                             AS `1.2.D`,                          -- Employment Rate In Relevant Jobs (%) (Denominator)
    r.n_1_2                                                             AS `1.2.N`,                          -- Employment Rate In Relevant Jobs (%) (Numerator)
    ROUND(100 * r.n_1_2 / NULLIF(r.d_1_2, 0), 2)                        AS `1.2.R`,                          -- Employment Rate In Relevant Jobs (%) (Results), 100 * N / D
    r.m_1_2                                                             AS `Mechanism of collecting the data (1.2)`,
    r.d_2_1                                                             AS `2.1.D`,                          -- Assessment Quality Review (%) (Denominator)
    r.n_2_1                                                             AS `2.1.N`,                          -- Assessment Quality Review (%) (Numerator)
    ROUND(100 * r.n_2_1 / NULLIF(r.d_2_1, 0), 2)                        AS `2.1.R`,                          -- Assessment Quality Review (%) (Results), 100 * N / D
    r.m_2_1                                                             AS `Mechanism of collecting the data (2.1)`,
    r.d_2_2                                                             AS `2.2.D`,                          -- Retention Rate (FYR) (%) (Denominator)
    r.n_2_2                                                             AS `2.2.N`,                          -- Retention Rate (FYR) (%) (Numerator)
    ROUND(100 * r.n_2_2 / NULLIF(r.d_2_2, 0), 2)                        AS `2.2.R`,                          -- Retention Rate (FYR) (%) (Results), 100 * N / D
    r.m_2_2                                                             AS `Mechanism of collecting the data (2.2)`,
    r.d_2_3                                                             AS `2.3.D`,                          -- Employer Feedback In Work Placements (Out of 5) (Denominator)
    r.n_2_3                                                             AS `2.3.N`,                          -- Employer Feedback In Work Placements (Out of 5) (Numerator)
    ROUND(r.n_2_3 / NULLIF(r.d_2_3, 0), 2)                              AS `2.3.R`,                          -- Employer Feedback In Work Placements (Out of 5) (Results), N / D - To Be Checked
    r.m_2_3                                                             AS `Mechanism of collecting the data (2.3)`,
    r.d_2_4                                                             AS `2.4.D`,                          -- Employer Feedback In Employment (Out of 5) (Denominator)
    r.n_2_4                                                             AS `2.4.N`,                          -- Employer Feedback In Employment (Out of 5) (Numerator)
    ROUND(r.n_2_4 / NULLIF(r.d_2_4, 0), 2)                              AS `2.4.R`,                          -- Employer Feedback In Employment (Out of 5) (Results), N / D - To Be Checked
    r.m_2_4                                                             AS `Mechanism of collecting the data (2.4)`,
    r.d_2_5                                                             AS `2.5.D`,                          -- Rate of graduates obtaining microcredentials & licenses (%) (Denominator)
    r.n_2_5                                                             AS `2.5.N`,                          -- Rate of graduates obtaining microcredentials & licenses (%) (Numerator)
    ROUND(100 * r.n_2_5 / NULLIF(r.d_2_5, 0), 2)                        AS `2.5.R`,                          -- Rate of graduates obtaining microcredentials & licenses (%) (Results), 100 * N / D
    r.m_2_5                                                             AS `Mechanism of collecting the data (2.5)`,
    r.d_2_6                                                             AS `2.6.D`,                          -- Student Satisfaction with Learning Experience (Out of 5) (Denominator)
    r.n_2_6                                                             AS `2.6.N`,                          -- Student Satisfaction with Learning Experience (Out of 5) (Numerator)
    ROUND(r.n_2_6 / NULLIF(r.d_2_6, 0), 2)                              AS `2.6.R`,                          -- Student Satisfaction with Learning Experience (Out of 5) (Results), N / D - To Be Checked
    r.m_2_6                                                             AS `Mechanism of collecting the data (2.6)`,
    r.d_3_1                                                             AS `3.1.D`,                          -- Job Offer Post Work-Placement (%) (Denominator)
    r.n_3_1                                                             AS `3.1.N`,                          -- Job Offer Post Work-Placement (%) (Numerator)
    ROUND(100 * r.n_3_1 / NULLIF(r.d_3_1, 0), 2)                        AS `3.1.R`,                          -- Job Offer Post Work-Placement (%) (Results), 100 * N / D
    r.m_3_1                                                             AS `Mechanism of collecting the data (3.1)`,
    r.d_3_2                                                             AS `3.2.D`,                          -- Student Participation Rate in Work Placements (%) (Denominator)
    r.n_3_2                                                             AS `3.2.N`,                          -- Student Participation Rate in Work Placements (%) (Numerator)
    ROUND(100 * r.n_3_2 / NULLIF(r.d_3_2, 0), 2)                        AS `3.2.R`,                          -- Student Participation Rate in Work Placements (%) (Results), 100 * N / D
    r.m_3_2                                                             AS `Mechanism of collecting the data (3.2)`,
    r.d_3_3                                                             AS `3.3.D`,                          -- Joint Industry Courses (%) (Denominator)
    r.n_3_3                                                             AS `3.3.N`,                          -- Joint Industry Courses (%) (Numerator)
    ROUND(100 * r.n_3_3 / NULLIF(r.d_3_3, 0), 2)                        AS `3.3.R`,                          -- Joint Industry Courses (%) (Results), 100 * N / D
    r.m_3_3                                                             AS `Mechanism of collecting the data (3.3)`,
    r.d_3_4                                                             AS `3.4.D`,                          -- Industry Contributions (AED) (Denominator)
    r.n_3_4                                                             AS `3.4.N`,                          -- Industry Contributions (AED) (Numerator)
    ROUND(r.n_3_4 / NULLIF(r.d_3_4, 0), 2)                              AS `3.4.R`,                          -- Industry Contributions (AED) (Results), N / D - To Be Checked
    r.m_3_4                                                             AS `Mechanism of collecting the data (3.4)`,
    r.d_4_1                                                             AS `4.1.D`,                          -- Publication Ratio (Denominator)
    r.n_4_1                                                             AS `4.1.N`,                          -- Publication Ratio (Numerator)
    ROUND(r.n_4_1 / NULLIF(r.d_4_1, 0), 2)                              AS `4.1.R`,                          -- Publication Ratio (Results), N / D - To Be Checked
    r.m_4_1                                                             AS `Mechanism of collecting the data (4.1)`,
    r.d_4_2                                                             AS `4.2.D`,                          -- Field-Weighted Citations Impact (FWCI) (Denominator)
    r.n_4_2                                                             AS `4.2.N`,                          -- Field-Weighted Citations Impact (FWCI) (Numerator)
    ROUND(r.n_4_2 / NULLIF(r.d_4_2, 0), 2)                              AS `4.2.R`,                          -- Field-Weighted Citations Impact (FWCI) (Results), N / D - To Be Checked
    r.m_4_2                                                             AS `Mechanism of collecting the data (4.2)`,
    r.d_4_3                                                             AS `4.3.D`,                          -- Joint Industry Research (%) (Denominator)
    r.n_4_3                                                             AS `4.3.N`,                          -- Joint Industry Research (%) (Numerator)
    ROUND(100 * r.n_4_3 / NULLIF(r.d_4_3, 0), 2)                        AS `4.3.R`,                          -- Joint Industry Research (%) (Results), 100 * N / D
    r.m_4_3                                                             AS `Mechanism of collecting the data (4.3)`,
    r.d_4_4                                                             AS `4.4.D`,                          -- Student Participation Rate in Research (%) (Denominator)
    r.n_4_4                                                             AS `4.4.N`,                          -- Student Participation Rate in Research (%) (Numerator)
    ROUND(100 * r.n_4_4 / NULLIF(r.d_4_4, 0), 2)                        AS `4.4.R`,                          -- Student Participation Rate in Research (%) (Results), 100 * N / D
    r.m_4_4                                                             AS `Mechanism of collecting the data (4.4)`,
    r.d_4_5                                                             AS `4.5.D`,                          -- Impact Of Research (#) (Denominator)
    r.n_4_5                                                             AS `4.5.N`,                          -- Impact Of Research (#) (Numerator)
    ROUND(r.n_4_5 / NULLIF(r.d_4_5, 0), 2)                              AS `4.5.R`,                          -- Impact Of Research (#) (Results), N / D - To Be Checked
    r.m_4_5                                                             AS `Mechanism of collecting the data (4.5)`,
    r.d_4_6                                                             AS `4.6.D`,                          -- Awarded Intellectual Property (IP) (#) (Denominator)
    r.n_4_6                                                             AS `4.6.N`,                          -- Awarded Intellectual Property (IP) (#) (Numerator)
    ROUND(r.n_4_6 / NULLIF(r.d_4_6, 0), 2)                              AS `4.6.R`,                          -- Awarded Intellectual Property (IP) (#) (Results), N / D - To Be Checked
    r.m_4_6                                                             AS `Mechanism of collecting the data (4.6)`,
    r.d_5_1                                                             AS `5.1.D`,                          -- Global University and Subject Rankings (#) (Denominator)
    r.n_5_1                                                             AS `5.1.N`,                          -- Global University and Subject Rankings (#) (Numerator)
    ROUND(r.n_5_1 / NULLIF(r.d_5_1, 0), 2)                              AS `5.1.R`,                          -- Global University and Subject Rankings (#) (Results), N / D - To Be Checked
    r.m_5_1                                                             AS `Mechanism of collecting the data (5.1)`,
    r.d_5_2                                                             AS `5.2.D`,                          -- International Accreditation Status (%) (Denominator)
    r.n_5_2                                                             AS `5.2.N`,                          -- International Accreditation Status (%) (Numerator)
    ROUND(100 * r.n_5_2 / NULLIF(r.d_5_2, 0), 2)                        AS `5.2.R`,                          -- International Accreditation Status (%) (Results), 100 * N / D
    r.m_5_2                                                             AS `Mechanism of collecting the data (5.2)`,
    r.d_5_3                                                             AS `5.3.D`,                          -- Student Participation Rate in International Dual / Joint Degrees (%) (Denominator)
    r.n_5_3                                                             AS `5.3.N`,                          -- Student Participation Rate in International Dual / Joint Degrees (%) (Numerator)
    ROUND(100 * r.n_5_3 / NULLIF(r.d_5_3, 0), 2)                        AS `5.3.R`,                          -- Student Participation Rate in International Dual / Joint Degrees (%) (Results), 100 * N / D
    r.m_5_3                                                             AS `Mechanism of collecting the data (5.3)`,
    r.d_5_4                                                             AS `5.4.D`,                          -- International Research Collaboration (%) (Denominator)
    r.n_5_4                                                             AS `5.4.N`,                          -- International Research Collaboration (%) (Numerator)
    ROUND(100 * r.n_5_4 / NULLIF(r.d_5_4, 0), 2)                        AS `5.4.R`,                          -- International Research Collaboration (%) (Results), 100 * N / D
    r.m_5_4                                                             AS `Mechanism of collecting the data (5.4)`,
    r.d_6_1                                                             AS `6.1.D`,                          -- Academic events with Student Participation (#) (Denominator)
    r.n_6_1                                                             AS `6.1.N`,                          -- Academic events with Student Participation (#) (Numerator)
    ROUND(r.n_6_1 / NULLIF(r.d_6_1, 0), 2)                              AS `6.1.R`,                          -- Academic events with Student Participation (#) (Results), N / D - To Be Checked
    r.m_6_1                                                             AS `Mechanism of collecting the data (6.1)`,
    r.d_6_2                                                             AS `6.2.D`,                          -- Events & Initiatives for the Community (#) (Denominator)
    r.n_6_2                                                             AS `6.2.N`,                          -- Events & Initiatives for the Community (#) (Numerator)
    ROUND(r.n_6_2 / NULLIF(r.d_6_2, 0), 2)                              AS `6.2.R`,                          -- Events & Initiatives for the Community (#) (Results), N / D - To Be Checked
    r.m_6_2                                                             AS `Mechanism of collecting the data (6.2)`,
    DATE_FORMAT(r.modified_timestamp, '%Y-%m-%d')                      AS `Last Updated`
FROM (
    -- one row per OBF report, filled indicators pivoted into denominator / numerator / collection method columns
    SELECT
        o.id, o.college_id, o.acad_year_start, o.acad_year_end, o.scope, o.programme_id, o.modified_timestamp,
        MAX(CASE WHEN iv.code = '1.1' THEN iv.den END)        AS d_1_1,
        MAX(CASE WHEN iv.code = '1.1' THEN iv.num END)        AS n_1_1,
        MAX(CASE WHEN iv.code = '1.1' THEN iv.method END)     AS m_1_1,
        MAX(CASE WHEN iv.code = '1.2' THEN iv.den END)        AS d_1_2,
        MAX(CASE WHEN iv.code = '1.2' THEN iv.num END)        AS n_1_2,
        MAX(CASE WHEN iv.code = '1.2' THEN iv.method END)     AS m_1_2,
        MAX(CASE WHEN iv.code = '2.1' THEN iv.den END)        AS d_2_1,
        MAX(CASE WHEN iv.code = '2.1' THEN iv.num END)        AS n_2_1,
        MAX(CASE WHEN iv.code = '2.1' THEN iv.method END)     AS m_2_1,
        MAX(CASE WHEN iv.code = '2.2' THEN iv.den END)        AS d_2_2,
        MAX(CASE WHEN iv.code = '2.2' THEN iv.num END)        AS n_2_2,
        MAX(CASE WHEN iv.code = '2.2' THEN iv.method END)     AS m_2_2,
        MAX(CASE WHEN iv.code = '2.3' THEN iv.den END)        AS d_2_3,
        MAX(CASE WHEN iv.code = '2.3' THEN iv.num END)        AS n_2_3,
        MAX(CASE WHEN iv.code = '2.3' THEN iv.method END)     AS m_2_3,
        MAX(CASE WHEN iv.code = '2.4' THEN iv.den END)        AS d_2_4,
        MAX(CASE WHEN iv.code = '2.4' THEN iv.num END)        AS n_2_4,
        MAX(CASE WHEN iv.code = '2.4' THEN iv.method END)     AS m_2_4,
        MAX(CASE WHEN iv.code = '2.5' THEN iv.den END)        AS d_2_5,
        MAX(CASE WHEN iv.code = '2.5' THEN iv.num END)        AS n_2_5,
        MAX(CASE WHEN iv.code = '2.5' THEN iv.method END)     AS m_2_5,
        MAX(CASE WHEN iv.code = '2.6' THEN iv.den END)        AS d_2_6,
        MAX(CASE WHEN iv.code = '2.6' THEN iv.num END)        AS n_2_6,
        MAX(CASE WHEN iv.code = '2.6' THEN iv.method END)     AS m_2_6,
        MAX(CASE WHEN iv.code = '3.1' THEN iv.den END)        AS d_3_1,
        MAX(CASE WHEN iv.code = '3.1' THEN iv.num END)        AS n_3_1,
        MAX(CASE WHEN iv.code = '3.1' THEN iv.method END)     AS m_3_1,
        MAX(CASE WHEN iv.code = '3.2' THEN iv.den END)        AS d_3_2,
        MAX(CASE WHEN iv.code = '3.2' THEN iv.num END)        AS n_3_2,
        MAX(CASE WHEN iv.code = '3.2' THEN iv.method END)     AS m_3_2,
        MAX(CASE WHEN iv.code = '3.3' THEN iv.den END)        AS d_3_3,
        MAX(CASE WHEN iv.code = '3.3' THEN iv.num END)        AS n_3_3,
        MAX(CASE WHEN iv.code = '3.3' THEN iv.method END)     AS m_3_3,
        MAX(CASE WHEN iv.code = '3.4' THEN iv.den END)        AS d_3_4,
        MAX(CASE WHEN iv.code = '3.4' THEN iv.num END)        AS n_3_4,
        MAX(CASE WHEN iv.code = '3.4' THEN iv.method END)     AS m_3_4,
        MAX(CASE WHEN iv.code = '4.1' THEN iv.den END)        AS d_4_1,
        MAX(CASE WHEN iv.code = '4.1' THEN iv.num END)        AS n_4_1,
        MAX(CASE WHEN iv.code = '4.1' THEN iv.method END)     AS m_4_1,
        MAX(CASE WHEN iv.code = '4.2' THEN iv.den END)        AS d_4_2,
        MAX(CASE WHEN iv.code = '4.2' THEN iv.num END)        AS n_4_2,
        MAX(CASE WHEN iv.code = '4.2' THEN iv.method END)     AS m_4_2,
        MAX(CASE WHEN iv.code = '4.3' THEN iv.den END)        AS d_4_3,
        MAX(CASE WHEN iv.code = '4.3' THEN iv.num END)        AS n_4_3,
        MAX(CASE WHEN iv.code = '4.3' THEN iv.method END)     AS m_4_3,
        MAX(CASE WHEN iv.code = '4.4' THEN iv.den END)        AS d_4_4,
        MAX(CASE WHEN iv.code = '4.4' THEN iv.num END)        AS n_4_4,
        MAX(CASE WHEN iv.code = '4.4' THEN iv.method END)     AS m_4_4,
        MAX(CASE WHEN iv.code = '4.5' THEN iv.den END)        AS d_4_5,
        MAX(CASE WHEN iv.code = '4.5' THEN iv.num END)        AS n_4_5,
        MAX(CASE WHEN iv.code = '4.5' THEN iv.method END)     AS m_4_5,
        MAX(CASE WHEN iv.code = '4.6' THEN iv.den END)        AS d_4_6,
        MAX(CASE WHEN iv.code = '4.6' THEN iv.num END)        AS n_4_6,
        MAX(CASE WHEN iv.code = '4.6' THEN iv.method END)     AS m_4_6,
        MAX(CASE WHEN iv.code = '5.1' THEN iv.den END)        AS d_5_1,
        MAX(CASE WHEN iv.code = '5.1' THEN iv.num END)        AS n_5_1,
        MAX(CASE WHEN iv.code = '5.1' THEN iv.method END)     AS m_5_1,
        MAX(CASE WHEN iv.code = '5.2' THEN iv.den END)        AS d_5_2,
        MAX(CASE WHEN iv.code = '5.2' THEN iv.num END)        AS n_5_2,
        MAX(CASE WHEN iv.code = '5.2' THEN iv.method END)     AS m_5_2,
        MAX(CASE WHEN iv.code = '5.3' THEN iv.den END)        AS d_5_3,
        MAX(CASE WHEN iv.code = '5.3' THEN iv.num END)        AS n_5_3,
        MAX(CASE WHEN iv.code = '5.3' THEN iv.method END)     AS m_5_3,
        MAX(CASE WHEN iv.code = '5.4' THEN iv.den END)        AS d_5_4,
        MAX(CASE WHEN iv.code = '5.4' THEN iv.num END)        AS n_5_4,
        MAX(CASE WHEN iv.code = '5.4' THEN iv.method END)     AS m_5_4,
        MAX(CASE WHEN iv.code = '6.1' THEN iv.den END)        AS d_6_1,
        MAX(CASE WHEN iv.code = '6.1' THEN iv.num END)        AS n_6_1,
        MAX(CASE WHEN iv.code = '6.1' THEN iv.method END)     AS m_6_1,
        MAX(CASE WHEN iv.code = '6.2' THEN iv.den END)        AS d_6_2,
        MAX(CASE WHEN iv.code = '6.2' THEN iv.num END)        AS n_6_2,
        MAX(CASE WHEN iv.code = '6.2' THEN iv.method END)     AS m_6_2
    FROM regulatory_obf_report o
    LEFT JOIN (
        -- filled indicators of each report; blank amounts / methods treated as not filled
        SELECT o2.id,
               TRIM(j.code)                                                    AS code,
               CAST(NULLIF(TRIM(j.den), '') AS DECIMAL(20, 4))                  AS den,
               CAST(NULLIF(TRIM(j.num), '') AS DECIMAL(20, 4))                  AS num,
               LEFT(NULLIF(TRIM(REPLACE(REPLACE(j.method, '', ''), '
', ' ')), ''), 255) AS method -- TEXT(255), line breaks flattened
        FROM regulatory_obf_report o2
        JOIN JSON_TABLE(o2.indicator_values, '$[*]' COLUMNS (
                 code   VARCHAR(10)   PATH '$.code',
                 den    VARCHAR(50)   PATH '$.denominator',
                 num    VARCHAR(50)   PATH '$.numerator',
                 method VARCHAR(1000) PATH '$.collectionMethod'
             )) j
        WHERE o2.acad_year_start * 100 + MOD(o2.acad_year_end, 100) = {{academic_year}}
    ) iv ON iv.id = o.id
    WHERE o.acad_year_start * 100 + MOD(o.acad_year_end, 100) = {{academic_year}}
    GROUP BY o.id, o.college_id, o.acad_year_start, o.acad_year_end, o.scope, o.programme_id, o.modified_timestamp
) r
JOIN college c                               ON c.college_id = r.college_id
LEFT JOIN college_regulatory_details crd     ON crd.college_id = r.college_id
LEFT JOIN programme p                        ON p.programme_id = r.programme_id AND r.scope = 'PROGRAMME'
ORDER BY `Institution Name`, `Academic Year`, `OBEF Level`, `Program Code`;
