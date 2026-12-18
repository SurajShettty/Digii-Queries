-- Faculty course feedback report (feedback module).
-- One row per term + faculty + course for every faculty assigned to a course in a feedback session,
-- including faculties with no submitted feedback yet (Avg Score / %age blank, Responses = 0).
--   Avg Score = average of submitted single-select answers, each rescaled to 0-5 by the question's top option score
--   %age      = Avg Score as a percentage of 5
--   Responses = students who submitted feedback with at least one scored answer
-- Drafts (not submitted), text / multi-select questions and options without a score are not counted.
-- Optional filter: uncomment the term filter in the WHERE clause.
-- MySQL 5.x compatible: no CTEs / window functions.
SELECT
    t.name                                                              AS `Term Name`,
    TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''), NULLIF(TRIM(ua.m_name), ''),
                        NULLIF(TRIM(ua.l_name), '')))                   AS `Faculty Name`,
    COALESCE(NULLIF(TRIM(tc.course_name), ''), NULLIF(TRIM(dcv.course_name), ''), co.course_name) AS `Course Name`,
    COALESCE(NULLIF(TRIM(tc.course_code), ''), NULLIF(TRIM(dcv.course_code), ''), co.course_code) AS `Course Code`,
    ROUND(SUM(sc.score_sum) / NULLIF(SUM(sc.answers), 0) * 5, 2)        AS `Avg Score`,
    ROUND(SUM(sc.score_sum) / NULLIF(SUM(sc.answers), 0) * 100, 1)      AS `%age`,
    IFNULL(SUM(sc.students), 0)                                         AS `Responses`
FROM feedback_course_faculty_template fcft
JOIN feedback_session fs                    ON fs.id = fcft.session_id
JOIN class cl                               ON cl.id = fcft.class_id
LEFT JOIN term t                            ON t.id = COALESCE(fs.term_id, cl.term_id)
LEFT JOIN course co                         ON co.course_id = cl.course_id
LEFT JOIN term_course tc                    ON tc.term_id = cl.term_id AND tc.course_id = cl.course_id
LEFT JOIN course_version dcv                ON dcv.course_id = cl.course_id AND dcv.is_default = 1
LEFT JOIN user_attributes ua                ON ua.ukid = fcft.faculty_ukid
LEFT JOIN (
    -- submitted scored answers per faculty-course template, each rescaled to 0-1
    SELECT fsts.feedback_course_faculty_template_id                     AS fcft_id,
           SUM(o.option_score / qm.max_score)                           AS score_sum,
           COUNT(*)                                                     AS answers,
           COUNT(DISTINCT fsts.student_session_id)                      AS students
    FROM feedback_student_template_status fsts
    JOIN feedback_student_response fsr          ON fsr.session_student_template_status_id = fsts.id
    JOIN feedback_template_section_question q   ON q.id = fsr.question_id AND q.question_type = 'SINGLE_SELECT'
    JOIN feedback_template_question_option o    ON o.id = fsr.option_id
    JOIN (
        -- top option score per question
        SELECT feedback_question_id, MAX(option_score) AS max_score
        FROM feedback_template_question_option
        GROUP BY feedback_question_id
        HAVING MAX(option_score) > 0
    ) qm                                        ON qm.feedback_question_id = o.feedback_question_id
    WHERE fsts.submitted = 1
    GROUP BY fsts.feedback_course_faculty_template_id
) sc                                        ON sc.fcft_id = fcft.id
-- WHERE t.id IN ({{term_ids}})
GROUP BY t.id, t.name,fs.session_name, fcft.faculty_ukid, cl.course_id, `Faculty Name`, `Course Name`, `Course Code`
ORDER BY `Faculty Name`, `Term Name`, `Course Name`;
