WITH enrolled AS (
    SELECT
        esce.term_course_id,
        COUNT(DISTINCT espe.ukid) AS enrolled_students
    FROM your_schema.ems_student_programme_enrollment espe
    JOIN your_schema.ems_student_course_enrollment esce
        ON espe.id = esce.student_programme_enrollment_id
    WHERE esce.enrollment_status IN ('AUTO_ENROLLED', 'ENROLLED')
    GROUP BY esce.term_course_id
),
mapping AS (
    SELECT
        eecs.course_id,
        ee.term_id,
        ee.name                 AS examination_name,
        eecs.grade_schema_id,
        eecs.examination_schema_id
    FROM your_schema.ems_examination_course_schema eecs
    JOIN your_schema.ems_examination ee
        ON eecs.examination_id = ee.id
)
SELECT
    co.course_name,
    c.course_code,
    co.course_credits                       AS credits,
    COALESCE(d.department_name, '')         AS department_name,
    d.department_id,
    COALESCE(d.alt_name, '')                AS department_alt_name,
    COALESCE(en.enrolled_students, 0)       AS enrolled_students,
    COALESCE(gs.name, '')                   AS grade_schema,
    ees.total_marks                         AS total_marks,
    ees.name                                AS examination_schema,
    t.id                                    AS term_id,
    t.name                                  AS term,
    m.examination_name,
    tc.id                                   AS term_course_id,
    (t.starts <= CURRENT_DATE AND t.ends >= CURRENT_DATE) AS is_term_active,
    (m.course_id IS NOT NULL)               AS is_mapped
FROM your_schema.term_course tc
JOIN your_schema.term t
    ON t.id = tc.term_id
LEFT JOIN your_schema.course_version co
    ON co.course_id = tc.course_id
LEFT JOIN your_schema.course c
    ON c.course_id = tc.course_id
LEFT JOIN your_schema.department d
    ON c.department_id = d.department_id
LEFT JOIN mapping m
    ON m.course_id = tc.course_id
   AND m.term_id   = tc.term_id
LEFT JOIN your_schema.grade_schema gs
    ON m.grade_schema_id = gs.id
LEFT JOIN your_schema.ems_examination_schema ees
    ON m.examination_schema_id = ees.id
LEFT JOIN enrolled en
    ON en.term_course_id = tc.id
WHERE
    (t.starts <= CURRENT_DATE AND t.ends >= CURRENT_DATE)   -- active terms
    OR t.ends < CURRENT_DATE;                               -- past terms