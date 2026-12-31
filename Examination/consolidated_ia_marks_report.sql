-- Module: Examination — Consolidated Final IA (CWA) Marks, long format (collpoll_university)
-- One row per student x course: the student's final IA (CWA) marks from the LMS GRADEBOOK.
--
-- Source: LMS gradebook, NOT the EMS examination tables.
--   class (term_id, course_id)
--     -> class_component (is_final_component = 1)        the CWA column of the gradebook
--     -> class_component_composition                     its parts, each with a weightage:
--          child class_component  -> class_component_marks
--          class_assessment       -> class_assessment_marks
--
-- How the CWA marks are worked out:
--   The stored CWA in class_component_marks is often 0 / missing even though the CWA is
--   configured and its parts have marks. So the CWA is also calculated from its parts:
--     part marks = weightage / 100 * child marks
--     a child component's marks = its stored value, or (if 0 / missing) the sum of its own parts
--   Gradebook CWA = stored CWA if > 0, else the calculated CWA.
--
--   EMS fallback: in some courses the gradebook CWA is only a placeholder (max marks 1, no
--   parts configured, stored 0) and the real marks are in EMS (Course Results screen,
--   ems_examination_student_marks, pushed by Sync Marks). No labels are used: every EMS column
--   whose component type is 'Internals' is added up, skipping columns that are
--   empty for the whole course (placeholders). E.g.
--     25CAI180, term 41: 'Class Work Assessment' 46/50 (IA 25 + AAT 21)
--     25CHE120, term 41: 'CIE Theory' 28.15/50 + 'CIE Practical' 13/25 = 41.15/75
--                        ('Class Work Assessment' 0/1 is empty for everyone, so skipped)
--
--   IA Marks = gradebook CWA if > 0, else the EMS internals total, else gradebook (0).
--   Max Marks follows the source used. `Marks Source` says which was used.
--
-- Filters are written into the query: change the lines marked  -- FILTER.
--
-- Caveats:
--   * Section / batch are the student's CURRENT values on student_profile.
--   * Components nested more than two levels below the CWA are taken at their stored value.
--   * One row per student x course. If the student is in more than one class of the course
--     (e.g. theory + lab), the highest gradebook CWA is used and `Class` lists all of them.
--   * EMS marks are only as fresh as the last Sync Marks; they are used only when the
--     gradebook gives 0 / nothing.
--   * An EMS internal column where every student in the course scored 0 is treated as an
--     empty placeholder and left out of both marks and max marks.

WITH
-- students in scope (filter first, so every marks table below is cut down to them)
stu AS (
    SELECT sp.ukid, sp.year_of_joining, p.programme_name, ps.programme_section_name, d.department_name
    FROM student_profile sp
    JOIN programme p                ON p.programme_id = sp.programme_id
    LEFT JOIN department d          ON d.department_id = p.department_id
    LEFT JOIN programme_section ps  ON ps.programme_section_id = sp.section_id
    WHERE sp.year_of_joining = 2025                              -- FILTER: batch (remove for all)
      -- AND p.programme_name = 'B.Tech ...'                     -- FILTER: programme (optional, exact name)
      -- AND ps.programme_section_name = 'Section A'             -- FILTER: section (optional)
),
-- gradebook components of the term's classes
tcomp AS (
    SELECT cc.id, cc.name, cc.maximum_marks, cc.is_final_component,
           c.id AS class_id, c.batch, c.term_id, c.course_id
    FROM class c
    JOIN class_component cc ON cc.class_id = c.id
    WHERE c.term_id = 41                                         -- FILTER: term id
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
    JOIN class c             ON c.id = ca.class_id AND c.term_id = 41   -- FILTER: term id
    JOIN stu s               ON s.ukid = am.student_ukid
),
-- composition rows of the term's components
comp_tree AS (
    SELECT ccc.parent_component_id, ccc.component_id, ccc.assessment_id, ccc.weightage,
           p.is_final_component AS parent_is_final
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
          WHERE t.parent_is_final = 1
          UNION ALL
          SELECT t.parent_component_id, a.student_ukid, t.weightage / 100 * a.marks
          FROM comp_tree t JOIN asmt_marks a ON a.assessment_id = t.assessment_id
          WHERE t.parent_is_final = 1) u
    GROUP BY component_id, student_ukid
),
-- one row per CWA x student
cwa AS (
    SELECT u.component_id, u.student_ukid,
           MAX(u.stored) AS stored_marks,
           COALESCE(NULLIF(MAX(u.stored), 0), MAX(u.calc), MAX(u.stored)) AS marks
    FROM (SELECT m.component_id, m.student_ukid, m.marks AS stored, NULL AS calc
          FROM comp_marks m JOIN tcomp p ON p.id = m.component_id AND p.is_final_component = 1
          UNION ALL
          SELECT component_id, student_ukid, NULL, marks FROM calc2) u
    GROUP BY u.component_id, u.student_ukid
),
-- gradebook CWA per course x student
gb AS (
    SELECT tc.id AS term_course_id, w.student_ukid,
           GROUP_CONCAT(DISTINCT fc.batch ORDER BY fc.batch SEPARATOR ', ') AS class_name,
           MAX(fc.maximum_marks)                                           AS max_marks,
           MAX(w.marks)                                                    AS marks,
           MAX(COALESCE(w.stored_marks, 0))                                AS stored_marks
    FROM cwa w
    JOIN tcomp fc       ON fc.id = w.component_id
    JOIN term_course tc ON tc.term_id = fc.term_id AND tc.course_id = fc.course_id
    GROUP BY tc.id, w.student_ukid
),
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
-- EMS internals total per course x student
ems AS (
    SELECT c.term_course_id, c.student_ukid,
           SUM(c.marks)         AS marks,
           MAX(c.is_attended)   AS is_attended,
           SUM(c.maximum_marks) AS max_marks
    FROM ems_col c
    JOIN ems_used u ON u.term_course_id = c.term_course_id
                   AND u.exam_schema_composition_id = c.exam_schema_composition_id
    GROUP BY c.term_course_id, c.student_ukid
),
-- one row per course x student: gradebook CWA if > 0, else EMS internals total, else gradebook (0)
final AS (
    SELECT k.term_course_id, k.student_ukid, g.class_name,
           CASE WHEN g.marks > 0         THEN g.marks
                WHEN e.marks IS NOT NULL THEN e.marks
                ELSE g.marks END                                         AS marks,
           CASE WHEN g.marks > 0         THEN g.max_marks
                WHEN e.marks IS NOT NULL THEN e.max_marks
                ELSE g.max_marks END                                     AS max_marks,
           CASE WHEN g.marks > 0 AND g.stored_marks > 0 THEN 'Gradebook (stored)'
                WHEN g.marks > 0                        THEN 'Gradebook (calculated)'
                WHEN e.marks IS NOT NULL                THEN 'EMS (internals total)'
                ELSE 'Gradebook (stored)' END                            AS source
    FROM (SELECT term_course_id, student_ukid FROM gb
          UNION
          SELECT term_course_id, student_ukid FROM ems) k
    LEFT JOIN gb g  ON g.term_course_id = k.term_course_id AND g.student_ukid = k.student_ukid
    LEFT JOIN ems e ON e.term_course_id = k.term_course_id AND e.student_ukid = k.student_ukid
)
SELECT
    t.name                                                  AS `Term`,
    s.department_name                                       AS `Department`,
    s.programme_name                                        AS `Programme`,
    s.year_of_joining                                       AS `Batch`,
    s.programme_section_name                                AS `Section`,
    ua.registration_id                                      AS `USN No.`,
    TRIM(CONCAT_WS(' ', ua.f_name, ua.m_name, ua.l_name))   AS `Student Name`,
    COALESCE(cv.course_code, crs.course_code)               AS `Course Code`,
    COALESCE(cv.course_name, crs.course_name)               AS `Course Name`,
    f.class_name                                            AS `Class`,
    f.marks                                   AS `IA Marks`,
    f.max_marks                                AS `Max Marks`,
    f.source                                                AS `Marks Source`
FROM final f
JOIN term_course tc             ON tc.id = f.term_course_id
JOIN term t                     ON t.id = tc.term_id
LEFT JOIN course_version cv     ON cv.id = tc.course_version_id
LEFT JOIN course crs            ON crs.course_id = tc.course_id
JOIN stu s                      ON s.ukid = f.student_ukid
JOIN user_attributes ua         ON ua.ukid = f.student_ukid
ORDER BY ua.registration_id, `Course Code`;
e