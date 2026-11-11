-- Institute - Partnerships report (CHEDS/KHDA INSTITUTE - PARTNERSHIPS sheet).
-- One row per partnership agreement (MOU Management) active in the reporting year, columns in the order of the spec (seq 1 - 23).
-- Sources: mou_agreement (partnership), mou_partner (partner), mou_agreement_entity (owning institution entities),
--   mou_agreement_field_value / mou_partner_field_value + mou_custom_field (system_key) + mou_custom_field_option
--   (Partner Type, Industry, Agreement Type, Partnership Type, Category, Area of Specialization dropdowns),
--   college + college_regulatory_details (institution code), institution_entity / institution_layer (college / department).
-- mou_* tenant_id = college.college_id.
-- Coded columns return the Digii value; apply_khda_codes.py maps them to the KHDA lists:
--   Partner Type -> partnertype, Partnership Category -> eventcategory, Partnership Type -> partnershiptype,
--   Partner Industry -> employmentindustry, Country -> country, Agreement type -> agreementtype,
--   Area of Specialization -> areaofspecialization (CIP).
-- Contributions are coded here: F = financial, I = in-kind, B = both, NA = not applicable. Amounts are assumed to be AED.
-- Filter: {{academic_year}} = Academic Year code from academic_period_filter.sql, e.g. 202526 (2025-26).
--   A partnership is reported when it overlaps that academic year, taken as 1 Sep <start year> - 31 Aug <start year + 1>
--   (started on / before 31 Aug and no end date or ended on / after 1 Sep). Year = start year of the academic year, e.g. 2025.
-- MySQL 5.x compatible: no CTEs / window functions.
SELECT
    COALESCE(NULLIF(TRIM(crd.regulator_institution_code), ''),
             c.university_code)                                         AS `Institution Code`,              -- regulator institution code, falls back to the university code
    c.college_name                                                      AS `Institution Name`,
    COALESCE(ent.departments, 'Institution')                            AS `Department`,                    -- To Be Checked: owning institution entities ('; ' separated), 'Institution' when the agreement is institution level
    COALESCE(ent.colleges, 'NA')                                        AS `College`,                       -- To Be Checked: owning entities (or their parents) in the College layer, else NA
    FLOOR({{academic_year}} / 100)                                      AS `Year`,                          -- start year of the academic year, e.g. 202526 -> 2025
    a.partnership_code                                                  AS `Partnership ID`,
    TRIM(p.name)                                                        AS `Partner Name`,
    pf.partner_type                                                     AS `Partner Type`,                  -- KHDA list partnertype (e.g. CP)
    af.category                                                         AS `Partnership Category`,          -- KHDA list eventcategory (e.g. AC)
    af.partnership_type                                                 AS `Partnership Type`,              -- KHDA list partnershiptype (e.g. RC)
    pf.industry                                                         AS `Partner Industry`,              -- KHDA list employmentindustry
    COALESCE(NULLIF(TRIM(p.country_name), ''), co.name)                 AS `Country`,                       -- KHDA list country (ISO alpha-2, e.g. AE)
    NULLIF(TRIM(p.website), '')                                         AS `Partner Website`,
    NULLIF(TRIM(a.description), '')                                     AS `Partnership Description`,
    af.agreement_type                                                   AS `Agreement type`,                -- KHDA list agreementtype (MOU / CRT)
    af.area_of_specialization                                           AS `Area of Specialization`,        -- KHDA list areaofspecialization (CIP code)
    DATE_FORMAT(a.start_date, '%d/%m/%Y')                               AS `Start Date`,
    COALESCE(DATE_FORMAT(a.end_date, '%d/%m/%Y'), '01/01/9999')         AS `End Date`,                      -- continuous partnership (no end date) -> 01/01/9999
    CASE a.partner_contribution WHEN 'FINANCIAL' THEN 'F'
                                WHEN 'IN_KIND'   THEN 'I'
                                WHEN 'BOTH'      THEN 'B'
                                ELSE 'NA' END                           AS `Partner contribution`,
    IF(a.partner_contribution IN ('FINANCIAL', 'BOTH'),
       COALESCE(a.partner_contribution_amount, 0), 0)                   AS `Value of PARTNER Contribution towards Partnership`, -- AED, 0 when no financial contribution
    CASE a.hei_contribution WHEN 'FINANCIAL' THEN 'F'
                            WHEN 'IN_KIND'   THEN 'I'
                            WHEN 'BOTH'      THEN 'B'
                            ELSE 'NA' END                               AS `HEI Contribution`,
    IF(a.hei_contribution IN ('FINANCIAL', 'BOTH'),
       COALESCE(a.hei_contribution_amount, 0), 0)                       AS `Value of University Contribution towards Partnership`, -- AED, 0 when no financial contribution
    DATE_FORMAT(GREATEST(COALESCE(a.modified_timestamp, a.created_timestamp),
                         COALESCE(p.modified_timestamp, p.created_timestamp, a.modified_timestamp, a.created_timestamp)),
                '%Y-%m-%d')                                             AS `Last Updated`
FROM mou_agreement a
JOIN mou_partner p                         ON p.id = a.partner_id AND IFNULL(p.is_deleted, 0) = 0
LEFT JOIN country co                       ON co.id = p.country_id
LEFT JOIN college c                        ON c.college_id = a.tenant_id
LEFT JOIN college_regulatory_details crd   ON crd.college_id = c.college_id
LEFT JOIN (
    -- agreement dropdown fields, by system key
    SELECT v.agreement_id,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'AGREEMENT_TYPE'         THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS agreement_type,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'PARTNERSHIP_TYPE'       THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS partnership_type,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'CATEGORY'               THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS category,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'AREA_OF_SPECIALIZATION' THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS area_of_specialization
    FROM mou_agreement_field_value v
    JOIN mou_custom_field f             ON f.id = v.field_id AND IFNULL(f.is_deleted, 0) = 0 AND f.system_key IS NOT NULL
    LEFT JOIN mou_custom_field_option o ON o.id = v.option_id
    GROUP BY v.agreement_id
) af ON af.agreement_id = a.id
LEFT JOIN (
    -- partner dropdown fields, by system key
    SELECT v.partner_id,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'PARTNER_TYPE' THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS partner_type,
           GROUP_CONCAT(DISTINCT CASE WHEN f.system_key = 'INDUSTRY'     THEN COALESCE(o.value, v.value) END SEPARATOR '; ') AS industry
    FROM mou_partner_field_value v
    JOIN mou_custom_field f             ON f.id = v.field_id AND IFNULL(f.is_deleted, 0) = 0 AND f.system_key IS NOT NULL
    LEFT JOIN mou_custom_field_option o ON o.id = v.option_id
    GROUP BY v.partner_id
) pf ON pf.partner_id = a.partner_id
LEFT JOIN (
    -- owning institution entities of the agreement; College = the entity or its nearest parent (up to 3 levels) in the College layer
    SELECT e.agreement_id,
           GROUP_CONCAT(DISTINCT TRIM(COALESCE(ie.name, e.entity_name)) ORDER BY TRIM(COALESCE(ie.name, e.entity_name)) SEPARATOR '; ') AS departments,
           GROUP_CONCAT(DISTINCT TRIM(CASE WHEN l0.name LIKE '%College%' THEN ie.name
                                           WHEN l1.name LIKE '%College%' THEN p1.name
                                           WHEN l2.name LIKE '%College%' THEN p2.name
                                           WHEN l3.name LIKE '%College%' THEN p3.name END) SEPARATOR '; ') AS colleges
    FROM mou_agreement_entity e
    LEFT JOIN institution_entity ie ON ie.id = e.entity_id
    LEFT JOIN institution_layer l0  ON l0.id = ie.layer_id
    LEFT JOIN institution_entity p1 ON p1.id = ie.parent_entity_id
    LEFT JOIN institution_layer l1  ON l1.id = p1.layer_id
    LEFT JOIN institution_entity p2 ON p2.id = p1.parent_entity_id
    LEFT JOIN institution_layer l2  ON l2.id = p2.layer_id
    LEFT JOIN institution_entity p3 ON p3.id = p2.parent_entity_id
    LEFT JOIN institution_layer l3  ON l3.id = p3.layer_id
    WHERE IFNULL(e.is_deleted, 0) = 0
    GROUP BY e.agreement_id
) ent ON ent.agreement_id = a.id
WHERE IFNULL(a.is_deleted, 0) = 0
  AND a.start_date <= MAKEDATE(FLOOR({{academic_year}} / 100) + 1, 1) + INTERVAL 7 MONTH + INTERVAL 30 DAY   -- 31 Aug <start year + 1>
  AND (a.end_date IS NULL
       OR a.end_date >= MAKEDATE(FLOOR({{academic_year}} / 100), 1) + INTERVAL 8 MONTH)                    -- 1 Sep <start year>
ORDER BY `Institution Name`, `Partnership ID`;
