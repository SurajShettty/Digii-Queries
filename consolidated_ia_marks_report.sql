-- Module: Examination — Consolidated Final IA Marks Sheet (collpoll_university)
-- Layout of the "Final IA marks" sheet: one row per student of a programme / batch / section
-- for a term, one column per course, cell = the student's CWA (Class Work Assessment) marks
-- for that course, '-' where the student has no CWA mark for it (e.g. electives not taken).
--
-- IA here = CWA only. Mid-terms (MTE-I/II, IA1/IA2), attendance marks and other internal
-- assessments are NOT included.
--
-- How the data links up:
--   ems_examination_type (name = 'Class Work Assessment')
--     -> ems_examination_schema_composition.examination_type_id  (the CWA assessment per schema;
--        its exam_type_label varies: 'Class Work Assessment', 'Internal', 'LAB', 'Coursework' ...)
--     -> ems_examination_student_marks (student_ukid, term_course_id, marks)
--     -> term_course -> term / course
--   student_profile -> programme, year_of_joining (batch), section_id -> programme_section
--
-- Marks are the CWA marks as entered, out of the CWA assessment's maximum_marks (e.g. 50 for
-- theory, 75 for labs) — not scaled by component weightage.
-- Data check (Dec 2026): at most one CWA mark per student per course, so nothing is summed.
--
-- Caveats:
--   * Section / batch are the student's CURRENT values on student_profile.
--   * Marks are rounded to whole numbers (ROUND). Use CEIL if the institute rounds up.
--   * Variables are compared with CONVERT(... USING utf8mb4) COLLATE utf8mb4_unicode_ci
--     because user variables otherwise clash with the tables' collation (error 1267).

-- Parameters ---------------------------------------------------------------------------------
SET @term_id      = 83;                                  -- term id
SET @programme    = 'Masters of Computer Application';  -- programme_name
SET @batch_year   = 2024;                                -- year_of_joining; NULL = all batches
SET @section_name = NULL;                                -- programme_section_name, e.g. 'Section A'; NULL = all


-- ===========================================================================
-- 1) Long format — one row per student x course (for checking / BI tools)
-- ===========================================================================
SELECT
    t.name                                                  AS `Term`,
    d.department_name                                       AS `Department`,
    p.programme_name                                        AS `Programme`,
    sp.year_of_joining                                      AS `Batch`,
    ps.programme_section_name                               AS `Section`,
    ua.registration_id                                      AS `USN No.`,
    TRIM(CONCAT_WS(' ', ua.f_name, ua.m_name, ua.l_name))   AS `Student Name`,
    COALESCE(cv.course_code, crs.course_code)               AS `Course Code`,
    COALESCE(cv.course_name, crs.course_name)               AS `Course Name`,
    c.exam_type_label                                       AS `Assessment`,
    ROUND(m.marks, 0)                                       AS `CWA Marks`,
    ROUND(c.maximum_marks, 0)                               AS `Max Marks`,
    CASE m.is_attended WHEN 1 THEN 'Present' WHEN 0 THEN 'Absent' END AS `Attendance`
FROM ems_examination_student_marks m
JOIN ems_examination_schema_composition c ON c.id = m.exam_schema_composition_id
JOIN ems_examination_type et              ON et.id = c.examination_type_id
JOIN term_course tc                       ON tc.id = m.term_course_id
JOIN term t                               ON t.id  = tc.term_id
LEFT JOIN course_version cv               ON cv.id = tc.course_version_id
LEFT JOIN course crs                      ON crs.course_id = tc.course_id
JOIN user_attributes ua                   ON ua.ukid = m.student_ukid
JOIN student_profile sp                   ON sp.ukid = m.student_ukid
JOIN programme p                          ON p.programme_id = sp.programme_id
LEFT JOIN department d                    ON d.department_id = p.department_id
LEFT JOIN programme_section ps            ON ps.programme_section_id = sp.section_id
WHERE et.name = 'Class Work Assessment'
  AND tc.term_id = @term_id
  AND p.programme_name = CONVERT(@programme USING utf8mb4) COLLATE utf8mb4_unicode_ci
  AND (@batch_year   IS NULL OR sp.year_of_joining = @batch_year)
  AND (@section_name IS NULL OR ps.programme_section_name = CONVERT(@section_name USING utf8mb4) COLLATE utf8mb4_unicode_ci)
ORDER BY ua.registration_id, `Course Code`;


-- ===========================================================================
-- 2) Wide format — the sheet layout: Sl No | USN No. | Student Name | <one column per course>
--    The course columns depend on the term/section, so the pivot is built dynamically.
--    Run the parameters above plus everything below together as one script
--    (MySQL Workbench: Ctrl+Shift+Enter; DBeaver: Alt+X).
-- ===========================================================================
SET SESSION group_concat_max_len = 1000000;

SET @base = CONCAT('
  SELECT m.student_ukid, ua.registration_id,
         TRIM(CONCAT_WS('' '', ua.f_name, ua.m_name, ua.l_name)) AS student_name,
         COALESCE(cv.course_code, crs.course_code)              AS course_code,
         ROUND(m.marks, 0)                                      AS cwa_marks
  FROM ems_examination_student_marks m
  JOIN ems_examination_schema_composition c ON c.id = m.exam_schema_composition_id
  JOIN ems_examination_type et              ON et.id = c.examination_type_id
  JOIN term_course tc                       ON tc.id = m.term_course_id
  LEFT JOIN course_version cv               ON cv.id = tc.course_version_id
  LEFT JOIN course crs                      ON crs.course_id = tc.course_id
  JOIN user_attributes ua                   ON ua.ukid = m.student_ukid
  JOIN student_profile sp                   ON sp.ukid = m.student_ukid
  JOIN programme p                          ON p.programme_id = sp.programme_id
  LEFT JOIN programme_section ps            ON ps.programme_section_id = sp.section_id
  WHERE et.name = ''Class Work Assessment''
    AND tc.term_id = ', @term_id, '
    AND p.programme_name = ', QUOTE(@programme), '
    AND (', COALESCE(@batch_year, 'NULL'), ' IS NULL OR sp.year_of_joining = ', COALESCE(@batch_year, 'NULL'), ')
    AND (', QUOTE(@section_name), ' IS NULL OR ps.programme_section_name = ', QUOTE(@section_name), ')');

-- build one column per course
SET @cols_sql = CONCAT('
  SELECT GROUP_CONCAT(
           CONCAT(''COALESCE(CAST(MAX(CASE WHEN course_code = '''''', course_code,
                  '''''' THEN cwa_marks END) AS CHAR), ''''-'''') AS `'', course_code, ''`'')
           ORDER BY course_code SEPARATOR '', '')
  INTO @cols
  FROM (SELECT DISTINCT course_code FROM (', @base, ') b) x');
PREPARE stmt FROM @cols_sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = CONCAT('
  SELECT ROW_NUMBER() OVER (ORDER BY registration_id) AS `Sl No`,
         registration_id AS `USN No.`,
         student_name    AS `Student Name`, ', @cols, '
  FROM (', @base, ') b
  GROUP BY student_ukid, registration_id, student_name
  ORDER BY registration_id');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
