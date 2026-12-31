-- Module: Examination — IA Attendance and Marks Report, long format (collpoll_university)
-- One row per student x course for a term: the student's IA marks and attendance % in that course.
--
-- Sources:
--   Students x courses : class_student -> class (term_id, course_id) -> term_course
--                        (every course the student is registered in for the term;
--                         labs are separate courses, so they get their own rows)
--   IA (CWA) marks     : LMS gradebook first, EMS as fallback
--                        Gradebook: class -> class_component (is_final_component = 1, the CWA
--                          column, whatever it is named)
--                          stored value in class_component_marks if > 0, else CALCULATED from
--                          its parts via class_component_composition, two levels deep:
--                            part marks = weightage / 100 * child marks, where a child is a
--                            class_component (stored, or its own parts if 0) or a
--                            class_assessment (class_assessment_marks)
--                          matched on course_id + student_ukid
--                        EMS: ems_examination_student_marks
--                             -> ems_examination_schema_composition -> schema_component
--                             -> ems_examination_component_type (name = 'Internals')
--                          matched on term_course_id + student_ukid
--                          every internal column added up (no labels used), skipping columns
--                          that are empty for the whole course (placeholders, e.g. a 1-mark
--                          'Class Work Assessment' in 25CHE120)
--                        IA Marks = gradebook (stored / calculated) if > 0, else the EMS
--                        internals total ('AB' if EMS marks the student absent in all of it),
--                        else gradebook (0). Max marks follow the source used;
--                        `Marks Source` says which was used.
--                        Same logic as consolidated_ia_marks_report.sql.
--   Attendance         : class_attendance -> lesson (is_cancelled = 0)
--                          -> UDC_09_USER_ATTENDANCE_STATUS.final_status
--                        Present  = final_status 'PRESENT'
--                        Counted  = every marked lesson except 'DO_NOT_CONSIDER_FOR_ATTENDANCE'
--                        ATT %    = Present / Counted * 100, rounded to 2 decimals
--                        All classes of the course are combined (e.g. theory + tutorial batches).
--
-- Filters are written into the query: change the lines marked  -- FILTER.
--
-- Caveats:
--   * Section / batch are the student's CURRENT values on student_profile.
--   * Attendance counts only lessons where the student's attendance was marked.
--   * Lesson dates are compared with DATE(lesson.start), as in the other attendance queries.
--   * The gradebook CWA is the class's final column (is_final_component = 1), so its name
--     doesn't matter. The EMS fallback uses the component type, not the column labels.
--   * An EMS internal column where every student in the course scored 0 is treated as an
--     empty placeholder and left out of both marks and max marks.
--   * EMS marks are only as fresh as the last Sync Marks; they are used only when the
--     gradebook gives 0 / nothing.
--   * If a course has more than one class with an IA mark for the student, the HIGHEST is shown.

WITH
-- students in scope (filter first, so every table below is cut down to them)
stu AS (
    SELECT sp.ukid, sp.year_of_joining, p.programme_name, ps.programme_section_name, d.department_name
    FROM student_profile sp
    JOIN programme p                ON p.programme_id = sp.programme_id
    LEFT JOIN department d          ON d.department_id = p.department_id
    LEFT JOIN programme_section ps  ON ps.programme_section_id = sp.section_id
    WHERE sp.year_of_joining = 2025                                    -- FILTER: batch (remove for all)
      -- AND p.programme_name = 'B.Tech ...'                           -- FILTER: programme (optional, exact name)
      -- AND ps.programme_section_name = 'Section A'                   -- FILTER: section (optional)
),
-- the term's classes
tcls AS (
    SELECT c.id AS class_id, c.course_id, c.term_id
    FROM class c
    WHERE c.term_id = 41                                               -- FILTER: term id
),
-- every course each student is registered in for the term
sc AS (
    SELECT cs.ukid, tc.id AS term_course_id, tc.course_id
    FROM class_student cs
    JOIN tcls c         ON c.class_id = cs.class_id
    JOIN stu s          ON s.ukid = cs.ukid
    JOIN term_course tc ON tc.term_id = c.term_id AND tc.course_id = c.course_id
    GROUP BY cs.ukid, tc.id, tc.course_id
),
-- gradebook components of the term's classes; is_target = the class's final (CWA) column
tcomp AS (
    SELECT cc.id, cc.maximum_marks, c.course_id,
           cc.is_final_component AS is_target
    FROM tcls c
    JOIN class_component cc ON cc.class_id = c.class_id
),
-- stored component marks (term components x students in scope)
comp_marks AS (
    SELECT m.component_id, m.student_ukid, m.marks
    FROM class_component_marks m
    JOIN tcomp p ON p.id = m.component_id
    JOIN stu s   ON s.ukid = m.student_ukid
),
-- assessment marks (term classes x students in scope)
asmt_marks AS (
    SELECT am.assessment_id, am.student_ukid, am.marks
    FROM class_assessment_marks am
    JOIN class_assessment ca ON ca.id = am.assessment_id
    JOIN tcls c              ON c.class_id = ca.class_id
    JOIN stu s               ON s.ukid = am.student_ukid
),
-- composition rows of the term's components
comp_tree AS (
    SELECT ccc.parent_component_id, ccc.component_id, ccc.assessment_id, ccc.weightage, p.is_target
    FROM class_component_composition ccc
    JOIN tcomp p ON p.id = ccc.parent_component_id
),
-- level 1: every component calculated from its direct parts (stored marks)
calc1 AS (
    SELECT component_id, student_ukid, SUM(part) AS marks
    FROM (SELECT t.parent_component_id AS component_id, m.student_ukid, t.weightage / 100 * m.marks AS part
          FROM comp_tree t JOIN comp_marks m ON m.component_id = t.component_id
          UNION ALL
          SELECT t.parent_component_id, a.student_ukid, t.weightage / 100 * a.marks
          FROM comp_tree t JOIN asmt_marks a ON a.assessment_id = t.assessment_id) u
    GROUP BY component_id, student_ukid
),
-- every component's usable marks: stored if > 0, else calculated
eff AS (
    SELECT component_id, student_ukid,
           COALESCE(NULLIF(MAX(stored), 0), MAX(calc), MAX(stored)) AS marks
    FROM (SELECT component_id, student_ukid, marks AS stored, NULL AS calc FROM comp_marks
          UNION ALL
          SELECT component_id, student_ukid, NULL, marks FROM calc1) u
    GROUP BY component_id, student_ukid
),
-- level 2: the CWA calculated from its parts' usable marks
calc2 AS (
    SELECT component_id, student_ukid, SUM(part) AS marks
    FROM (SELECT t.parent_component_id AS component_id, e.student_ukid, t.weightage / 100 * e.marks AS part
          FROM comp_tree t JOIN eff e ON e.component_id = t.component_id
          WHERE t.is_target = 1
          UNION ALL
          SELECT t.parent_component_id, a.student_ukid, t.weightage / 100 * a.marks
          FROM comp_tree t JOIN asmt_marks a ON a.assessment_id = t.assessment_id
          WHERE t.is_target = 1) u
    GROUP BY component_id, student_ukid
),
-- IA marks: gradebook CWA per student x course (stored if > 0, else calculated from parts)
gb AS (
    SELECT p.course_id, w.student_ukid,
           MAX(w.marks)           AS marks,
           MAX(p.maximum_marks)   AS max_marks,
           MAX(w.stored)          AS stored_marks
    FROM (SELECT u.component_id, u.student_ukid,
                 MAX(COALESCE(u.stored, 0)) AS stored,
                 COALESCE(NULLIF(MAX(u.stored), 0), MAX(u.calc), MAX(u.stored)) AS marks
          FROM (SELECT m.component_id, m.student_ukid, m.marks AS stored, NULL AS calc
                FROM comp_marks m JOIN tcomp p ON p.id = m.component_id AND p.is_target = 1
                UNION ALL
                SELECT component_id, student_ukid, NULL, marks FROM calc2) u
          GROUP BY u.component_id, u.student_ukid) w
    JOIN tcomp p ON p.id = w.component_id
    GROUP BY p.course_id, w.student_ukid
),
-- IA marks: EMS fallback
-- EMS columns of the 'Internals' component type (every internal column on the
-- Course Results screen, whatever its label)
ems_col AS (
    SELECT m.term_course_id, m.student_ukid, m.exam_schema_composition_id,
           m.marks, m.is_attended, comp.maximum_marks
    FROM ems_examination_student_marks m
    JOIN ems_examination_schema_composition comp ON comp.id = m.exam_schema_composition_id
    JOIN ems_examination_schema_component sc    ON sc.id = comp.schema_component_id
    JOIN ems_examination_component_type ct      ON ct.id = sc.component_type_id
                                               AND ct.name = 'Internals'              -- FILTER: EMS internal component type
    JOIN term_course tc ON tc.id = m.term_course_id AND tc.term_id = 41               -- FILTER: term id
    JOIN stu s          ON s.ukid = m.student_ukid
),
-- columns actually in use: someone in the course scored > 0 (drops empty placeholders such as
-- a 1-mark 'Class Work Assessment' nobody filled in)
ems_used AS (
    SELECT term_course_id, exam_schema_composition_id
    FROM ems_col
    GROUP BY term_course_id, exam_schema_composition_id
    HAVING MAX(marks) > 0
),
-- EMS internals total per student x course
em AS (
    SELECT c.term_course_id, c.student_ukid,
           SUM(c.marks)         AS marks,
           MAX(c.is_attended)   AS is_attended,
           SUM(c.maximum_marks) AS max_marks
    FROM ems_col c
    JOIN ems_used u ON u.term_course_id = c.term_course_id
                   AND u.exam_schema_composition_id = c.exam_schema_composition_id
    GROUP BY c.term_course_id, c.student_ukid
),
-- attendance per student x course
att AS (
    SELECT ca.ukid, c.course_id,
           SUM(udc.final_status = 'PRESENT') AS present,
           COUNT(*)                          AS counted
    FROM tcls c
    JOIN class_attendance ca               ON ca.class_id = c.class_id
    JOIN stu s                             ON s.ukid = ca.ukid
    JOIN lesson l                          ON l.id = ca.lesson_id AND l.is_cancelled = 0
    JOIN UDC_09_USER_ATTENDANCE_STATUS udc ON udc.id = ca.status_id
                                          AND udc.final_status <> 'DO_NOT_CONSIDER_FOR_ATTENDANCE'
    -- WHERE DATE(l.start) BETWEEN '2025-09-01' AND '2025-10-15'      -- FILTER: attendance period (optional)
    GROUP BY ca.ukid, c.course_id
)
SELECT
    t.name                                                  AS `Term`,
    s.department_name                                       AS `Department`,
    s.programme_name                                        AS `Programme`,
    s.year_of_joining                                       AS `Batch`,
    s.programme_section_name                                AS `Section`,
    ua.registration_id                                      AS `USN`,
    TRIM(CONCAT_WS(' ', ua.f_name, ua.m_name, ua.l_name))   AS `Name`,
    COALESCE(cv.course_code, crs.course_code)               AS `Course Code`,
    COALESCE(cv.course_name, crs.course_name)               AS `Course Name`,
    CASE WHEN gb.marks > 0         THEN CAST(CAST(gb.marks AS DOUBLE) AS CHAR)
         WHEN em.is_attended = 0   THEN 'AB'
         WHEN em.marks IS NOT NULL THEN CAST(CAST(em.marks AS DOUBLE) AS CHAR)
         ELSE CAST(CAST(gb.marks AS DOUBLE) AS CHAR) END   AS `IA Marks`,
    CAST(CASE WHEN gb.marks > 0                               THEN gb.max_marks
              WHEN em.marks IS NOT NULL OR em.is_attended = 0 THEN em.max_marks
              ELSE gb.max_marks END AS DOUBLE)              AS `IA Max Marks`,
    CASE WHEN gb.marks > 0 AND gb.stored_marks > 0       THEN 'Gradebook (stored)'
         WHEN gb.marks > 0                               THEN 'Gradebook (calculated)'
         WHEN em.marks IS NOT NULL OR em.is_attended = 0 THEN 'EMS (internals total)'
         WHEN gb.marks IS NOT NULL                       THEN 'Gradebook (stored)'
         END                                                AS `Marks Source`,
    COALESCE(att.present, 0)                                AS `Classes Attended`,
    COALESCE(att.counted, 0)                                AS `Classes Held`,
    ROUND(att.present * 100 / NULLIF(att.counted, 0), 2)    AS `ATT %`
FROM sc
JOIN stu s                      ON s.ukid = sc.ukid
JOIN user_attributes ua         ON ua.ukid = sc.ukid
JOIN term_course tc             ON tc.id = sc.term_course_id
JOIN term t                     ON t.id = tc.term_id
LEFT JOIN course_version cv     ON cv.id = tc.course_version_id
LEFT JOIN course crs            ON crs.course_id = tc.course_id
LEFT JOIN gb                    ON gb.student_ukid = sc.ukid AND gb.course_id = sc.course_id
LEFT JOIN em                    ON em.student_ukid = sc.ukid AND em.term_course_id = sc.term_course_id
LEFT JOIN att                   ON att.ukid = sc.ukid AND att.course_id = sc.course_id
ORDER BY ua.registration_id, `Course Code`;
