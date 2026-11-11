-- Course Faculty report (CHEDS/KHDA format).
-- One row per course section (class) + programme + teaching faculty (class_faculty, substitutes excluded).
-- A class mapped to several programmes is listed once per programme. Programme comes from the class's programme batch
-- sections, else from the programmes of the students added to the class (custom classes), else from the class's term.
-- Academic periods are coded as <acad_year_start><term sequence>0, e.g. 2025-26 term 1 -> 202510. To be mapped (CHEDS Semester Code list)
-- Filter: {{academic_period}} = Academic Period code from academic_period_filter.sql, e.g. 202510.
-- Course version of a class = the term's course version (term_course), else the course's default version.
-- Regulatory faculty data (faculty type, course design share) comes from course_version_faculty_regulatory_data, matched on
-- that course version + the class faculty. Course design mode (PERCENTAGE / MINUTES) comes from course_version_regulatory_data.
-- Columns marked "Enhancement Required" / "To Be Checked" have no (confirmed) source field yet.
-- MySQL 5.x compatible: no CTEs / window functions.
SELECT DISTINCT
    c.university_code                                                   AS `Institution Code`,          -- CHEDS institution code to be mapped (KHDA Dict)
    c.college_name                                                      AS `Institution Name`,
    p.programme_code                                                    AS `Program Code`,              -- Program code to be mapped (KHDA Dict)
    p.programme_name                                                    AS `Program Name`,
    t.acad_year_start * 100 + t.sequence * 10                           AS `Academic Period`,
    COALESCE(NULLIF(TRIM(tc.course_name), ''), NULLIF(TRIM(cv.course_name), ''),
             co.course_name)                                            AS `Course Name`,   -- term snapshot, else term / default course version
    COALESCE(NULLIF(TRIM(tc.course_code), ''), NULLIF(TRIM(cv.course_code), ''),
             co.course_code)                                            AS `Course Code`,
    COALESCE(NULLIF(TRIM(cl.reference_id), ''), CAST(cl.id AS CHAR))    AS `Course Ref Number`,         -- section reference id, else class id
    CASE fr.faculty_type
        WHEN 'INSTITUTION' THEN 'H'
        WHEN 'INDUSTRY'    THEN 'I'
        WHEN 'OTHER'       THEN 'E'
        ELSE 'H'                                                                                         -- no regulatory row -> institution faculty
    END                                                                 AS `Faculty type`,
    ua.registration_id                                                  AS `Faculty/Staff ID`,
    TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''),
                        NULLIF(TRIM(ua.m_name), ''),
                        NULLIF(TRIM(ua.l_name), '')))                   AS `Faculty name`,
    CASE WHEN fr.faculty_type = 'INDUSTRY' THEN ui.industry END         AS `Name of the industry`,      -- To Be Checked: user_industry of the faculty (mandatory when Faculty type = I)
    CASE WHEN fr.faculty_type = 'INDUSTRY'
         THEN COALESCE(NULLIF(TRIM(a.email), ''), NULLIF(TRIM(ua.secondary_email), '')) END
                                                                        AS `Email of the industrial faculty`, -- login email, else secondary email (mandatory when Faculty type = I)
    NULL                                                                AS `Percentage of teaching workload`, -- Enhancement Required (0-100; no per-faculty teaching share captured)
    ROUND(CASE
        WHEN cvr.design_share_mode = 'MINUTES' AND dm.total_minutes > 0
            THEN fr.design_minutes * 100 / dm.total_minutes
        ELSE fr.design_share_percent
    END, 2)                                                             AS `Percentage of course design workload`, -- 0-100; MINUTES mode -> share of the version's total design minutes
    DATE_FORMAT(GREATEST(cf.modified_timestamp, cl.modified_timestamp,
                         IFNULL(fr.modified_timestamp, cf.modified_timestamp)), '%Y-%m-%d') AS `Last Updated`
FROM class_faculty cf
JOIN class cl                                ON cl.id = cf.class_id
JOIN term t                                  ON t.id = cl.term_id
JOIN user_attributes ua                      ON ua.ukid = cf.faculty_id
LEFT JOIN authenticator a                    ON a.ukid = ua.ukid
LEFT JOIN course co                          ON co.course_id = cl.course_id
LEFT JOIN term_course tc                     ON tc.term_id = cl.term_id AND tc.course_id = cl.course_id
LEFT JOIN course_version dcv                 ON dcv.course_id = cl.course_id AND dcv.is_default = 1
LEFT JOIN course_version cv                  ON cv.id = COALESCE(tc.course_version_id, dcv.id)
LEFT JOIN course_version_regulatory_data cvr ON cvr.course_version_id = cv.id
LEFT JOIN course_version_faculty_regulatory_data fr
                                             ON fr.course_version_id = cv.id AND fr.faculty_ukid = cf.faculty_id
LEFT JOIN (
    -- total design minutes per course version (for MINUTES design share mode)
    SELECT course_version_id, SUM(design_minutes) AS total_minutes
    FROM course_version_faculty_regulatory_data
    GROUP BY course_version_id
) dm ON dm.course_version_id = cv.id
LEFT JOIN (
    SELECT ukid, GROUP_CONCAT(DISTINCT NULLIF(TRIM(industry), '') SEPARATOR '; ') AS industry
    FROM user_industry
    GROUP BY ukid
) ui ON ui.ukid = cf.faculty_id
LEFT JOIN (
    -- programmes of a class: mapped programme batch sections, else programmes of the students added to the class
    SELECT class_id, programme_id
    FROM class_programme_batch_sections
    WHERE programme_id IS NOT NULL
    UNION
    SELECT cs.class_id, sp.programme_id
    FROM class_student cs
    JOIN student_profile sp ON sp.ukid = cs.ukid
    WHERE sp.programme_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM class_programme_batch_sections b
                      WHERE b.class_id = cs.class_id AND b.programme_id IS NOT NULL)
) cps ON cps.class_id = cl.id
LEFT JOIN programme p                        ON p.programme_id = COALESCE(cps.programme_id, cl.programme_id, t.programme_id)
LEFT JOIN college c                          ON c.college_id = COALESCE(p.college_id, t.college_id)
WHERE IFNULL(cf.is_substitute, 0) = 0
  AND t.acad_year_start * 100 + t.sequence * 10 = {{academic_period}}
ORDER BY `Academic Period` DESC, `Program Code`, `Course Code`, `Course Ref Number`, `Faculty/Staff ID`;
