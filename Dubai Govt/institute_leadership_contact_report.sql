-- Institute - Leadership Contact Information report (CHEDS/KHDA "Institute - Leadership CntInfo" sheet).
-- One row per leadership contact (regulatory_leadership_contact, Regulatory settings) of each institution (college).
-- Contacts are kept as current values (the table has no academic year), so the report lists the current contacts
--   and Academic Year = the selected {{academic_year}}.
-- Filter: {{academic_year}} = Academic Year code from academic_period_filter.sql, e.g. 202526 (2025-26).
-- contact_source / assistant_source:
--   STAFF    -> name, email and phones come from the linked staff user (user_attributes, authenticator, faculty /
--               admin profile). A typed value on the contact row takes precedence when one is entered.
--   EXTERNAL -> the typed name / email / phones on the contact row.
--   assistant_source NULL -> no Personal Assistant (assistant columns are empty).
-- Parent Organization / Position held at parent organization are filled for Board (BOT / BOG) groups only.
-- Columns marked "To Be Checked" need to be confirmed against the CHEDS definition / code list.
-- MySQL 5.x compatible: no CTEs / window functions.
SELECT
    COALESCE(NULLIF(TRIM(crd.regulator_institution_code), ''),
             c.university_code)                                         AS `Institution Code`,                  -- regulator institution code, falls back to the university code
    c.college_name                                                      AS `Institution Name`,
    {{academic_year}}                                                   AS `Academic Year`,                     -- selected academic year, e.g. 202526
    TRIM(rlc.position)                                                  AS `Executive position`,                -- Digii position text; coded to the Governance Positions list (PR / BOT / BOTC / BOG / BOGC) by khda_match/apply_khda_codes.py
    COALESCE(NULLIF(TRIM(rlc.name), ''),
             TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''),
                                 NULLIF(TRIM(ua.m_name), ''),
                                 NULLIF(TRIM(ua.l_name), ''))))         AS `Name`,
    COALESCE(NULLIF(TRIM(rlc.title), ''),
             NULLIF(TRIM(COALESCE(fp.salutation, ap.salutation)), ''))  AS `Title`,                             -- title on the contact, falls back to the staff salutation
    COALESCE(NULLIF(TRIM(rlc.email), ''), NULLIF(TRIM(a.email), ''))    AS `Email`,
    COALESCE(NULLIF(TRIM(rlc.office_phone), ''),
             NULLIF(TRIM(COALESCE(fp.office_phone, ap.office_phone)), '')) AS `Office phone number`,
    COALESCE(NULLIF(TRIM(rlc.mobile), ''),
             NULLIF(TRIM(a.phone), ''),
             NULLIF(TRIM(COALESCE(fp.phone, ap.phone)), ''))            AS `Mobile number`,                     -- blank when not available
    IF(bd.is_board, NULLIF(TRIM(rlc.parent_organisation), ''), NULL)   AS `Parent Organization`,               -- BOT / BOG members only
    IF(bd.is_board, NULLIF(TRIM(rlc.parent_position), ''), NULL)       AS `Position held at parent organization`, -- BOT / BOG members only
    CASE WHEN rlc.assistant_source IS NOT NULL THEN
         COALESCE(NULLIF(TRIM(rlc.assistant_name), ''),
                  NULLIF(TRIM(CONCAT_WS(' ', NULLIF(TRIM(pua.f_name), ''),
                                             NULLIF(TRIM(pua.m_name), ''),
                                             NULLIF(TRIM(pua.l_name), ''))), '')) END AS `Name of the Personal Assistant`,
    CASE WHEN rlc.assistant_source IS NOT NULL THEN
         COALESCE(NULLIF(TRIM(rlc.assistant_email), ''),
                  NULLIF(TRIM(pa.email), '')) END                       AS `Email of the Personal Assistant`,
    CASE WHEN rlc.assistant_source IS NOT NULL THEN
         COALESCE(NULLIF(TRIM(rlc.assistant_mobile), ''),
                  NULLIF(TRIM(pa.phone), ''),
                  NULLIF(TRIM(COALESCE(pfp.phone, pap.phone)), '')) END AS `Mobile number of the Personal Assistant`, -- blank when not available
    DATE_FORMAT(rlc.modified_timestamp, '%Y-%m-%d')                     AS `Last Updated`                       -- YYYY-MM-DD
FROM regulatory_leadership_contact rlc
JOIN (
    -- Board (BOT / BOG) member: board contact group, or a board position (KHDA codes BOT / BOTC / BOG / BOGC)
    SELECT r.id,
           (UPPER(r.contact_group) LIKE '%BOARD%' OR UPPER(r.contact_group) IN ('BOT', 'BOG')
            OR UPPER(TRIM(r.position)) IN ('BOT', 'BOTC', 'BOG', 'BOGC')
            OR LOWER(r.position) LIKE '%board%' OR LOWER(r.position) LIKE '%trustee%'
            OR LOWER(r.position) LIKE '%governor%') AS is_board
    FROM regulatory_leadership_contact r
) bd ON bd.id = rlc.id
JOIN college c                         ON c.college_id = rlc.college_id
LEFT JOIN college_regulatory_details crd ON crd.college_id = c.college_id
-- leadership contact (staff user)
LEFT JOIN user_attributes ua           ON ua.ukid = rlc.staff_ukid AND rlc.contact_source = 'STAFF'
LEFT JOIN authenticator a              ON a.ukid = ua.ukid
LEFT JOIN faculty_profile fp           ON fp.ukid = ua.ukid AND ua.user_type = 'faculty'
LEFT JOIN admin_profile ap             ON ap.ukid = ua.ukid AND ua.user_type = 'administrator'
-- personal assistant (staff user)
LEFT JOIN user_attributes pua          ON pua.ukid = rlc.assistant_staff_ukid AND rlc.assistant_source = 'STAFF'
LEFT JOIN authenticator pa             ON pa.ukid = pua.ukid
LEFT JOIN faculty_profile pfp          ON pfp.ukid = pua.ukid AND pua.user_type = 'faculty'
LEFT JOIN admin_profile pap            ON pap.ukid = pua.ukid AND pua.user_type = 'administrator'
ORDER BY `Institution Name`, rlc.contact_group, `Executive position`, `Name`;
