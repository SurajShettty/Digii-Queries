-- Module: Examination (EMS) — Answer sheet evaluator status
-- One row per student answer sheet: Student | Course | Answer Sheet No | Evaluator 1-3 with their own Status | Deadline
-- Evaluators are numbered in the order they were assigned (by answer sheet row id).
-- If an answer sheet has fewer evaluators, the unused Evaluator/Status columns come out NULL.
-- Put exam / course / term filters INSIDE the CTE so only the needed answer sheets are read and grouped.

WITH sheets AS (
    SELECT
        eas.question_paper_id,
        eas.examinee_ukid,
        eas.answer_sheet_number,
        eas.evaluator_ukid,
        eas.status,
        eas.deadline,
        t.name          AS term,
        esch.name       AS exam_name,
        crs.course_code,
        cv.course_name,
        ROW_NUMBER() OVER (
            PARTITION BY eas.question_paper_id, eas.examinee_ukid, eas.answer_sheet_number
            ORDER BY eas.id
        ) AS rn
    FROM ems_assessment_answer_sheet eas
    JOIN ems_assessment_question_paper eaqp ON eaqp.id = eas.question_paper_id
    JOIN ems_assessment ema                 ON ema.id = eaqp.assessment_id
    LEFT JOIN ems_assessment_schedule esch  ON esch.id = ema.assessment_schedule_id
    JOIN term_course tc                     ON tc.id = ema.term_course_id
    LEFT JOIN term t                        ON t.id = tc.term_id
    LEFT JOIN course_version cv             ON cv.id = tc.course_version_id
    LEFT JOIN course crs                    ON crs.course_id = cv.course_id
    -- current terms + terms that ended in the last 30 days
    WHERE ((t.starts <= CURRENT_DATE AND t.ends >= CURRENT_DATE)
        OR (t.ends < CURRENT_DATE AND t.ends >= CURRENT_DATE - INTERVAL '30' DAY))
    --   AND esch.name = '<exam name>'
    --   AND crs.course_code = '<course code>'
)
SELECT
    s.term,
    s.exam_name,
    stu.registration_id                                 AS student_reg_id,
    CONCAT(stu.f_name, ' ', stu.l_name)                 AS student_name,
    s.course_code,
    s.course_name,
    s.answer_sheet_number,
    MAX(CASE WHEN s.rn = 1 THEN COALESCE(ev.name, 'Not assigned') END)     AS evaluator_1,
    MAX(CASE WHEN s.rn = 1 THEN s.status END)           AS evaluator_1_status,
    MAX(CASE WHEN s.rn = 2 THEN COALESCE(ev.name, 'Not assigned') END)     AS evaluator_2,
    MAX(CASE WHEN s.rn = 2 THEN s.status END)           AS evaluator_2_status,
    MAX(CASE WHEN s.rn = 3 THEN COALESCE(ev.name, 'Not assigned') END)     AS evaluator_3,
    MAX(CASE WHEN s.rn = 3 THEN s.status END)           AS evaluator_3_status,
    -- safety net: any 4th+ evaluator as "Name (Reg ID) - Status", so nothing is silently dropped
    GROUP_CONCAT(CASE WHEN s.rn > 3
                      THEN CONCAT(COALESCE(ev.name, 'Not assigned'), ' - ', COALESCE(s.status, 'NA')) END
                 ORDER BY s.rn SEPARATOR ', ')          AS other_evaluators,
    COUNT(*)                                            AS total_evaluators,
    MAX(s.deadline)                                     AS deadline
FROM sheets s
JOIN user_attributes stu ON stu.ukid = s.examinee_ukid
LEFT JOIN (
    SELECT ukid, CONCAT(f_name, ' ', l_name, ' (', registration_id, ')') AS name
    FROM user_attributes
) ev ON ev.ukid = s.evaluator_ukid
GROUP BY
    s.question_paper_id, s.examinee_ukid, s.answer_sheet_number,
    s.term, s.exam_name, s.course_code, s.course_name,
    stu.registration_id, stu.f_name, stu.l_name
ORDER BY s.term, s.course_code, stu.registration_id;
