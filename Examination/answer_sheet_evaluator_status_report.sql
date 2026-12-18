-- Module: Examination (EMS) — Answer sheet evaluator status
-- One row per student answer sheet: Student | Course | Answer Sheet No | Evaluator 1-3 + Revaluation with Status | Deadline
-- Evaluator data comes from ems_answer_sheet_evaluator_slot (one row per evaluator slot on an answer sheet):
--   slot = FIRST / SECOND / THIRD / REVALUATION decides which Evaluator column a person goes in.
--   If a slot was assigned more than once (re-assignment), the latest row (highest id) is shown.
-- A sheet with no evaluator in a slot shows 'Not assigned' in that slot's column.
-- Put exam / course / term filters INSIDE the CTE so only the needed answer sheets are read and grouped.

WITH sheets AS (
    SELECT
        eas.id          AS answer_sheet_id,
        eas.examinee_ukid,
        eas.answer_sheet_number,
        t.name          AS term,
        esch.name       AS exam_name,
        crs.course_code,
        cv.course_name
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
),
slots AS (
    SELECT
        sl.answer_sheet_id,
        sl.slot,
        sl.status,
        sl.deadline,
        -- NULL-safe label: CONCAT() returns NULL if ANY part is NULL (faculty usually have no registration_id)
        CASE
            WHEN ev.ukid IS NULL THEN CONCAT('Unknown user (', sl.evaluator_ukid, ')')
            ELSE CONCAT(CONCAT_WS(' ', ev.f_name, ev.l_name),
                        IFNULL(CONCAT(' (', ev.registration_id, ')'), ''))
        END AS evaluator_name,
        ROW_NUMBER() OVER (PARTITION BY sl.answer_sheet_id, sl.slot ORDER BY sl.id DESC) AS rn
    FROM ems_answer_sheet_evaluator_slot sl
    JOIN sheets s                ON s.answer_sheet_id = sl.answer_sheet_id
    LEFT JOIN user_attributes ev ON ev.ukid = sl.evaluator_ukid
)
SELECT
    s.term,
    s.exam_name,
    stu.registration_id                                                     AS student_reg_id,
    TRIM(CONCAT_WS(' ', stu.f_name, stu.l_name))                            AS student_name,
    s.course_code,
    s.course_name,
    s.answer_sheet_number,
    COALESCE(MAX(CASE WHEN sl.slot = 'FIRST'  THEN sl.evaluator_name END), 'Not assigned') AS evaluator_1,
    MAX(CASE WHEN sl.slot = 'FIRST'  THEN sl.status END)                    AS evaluator_1_status,
    COALESCE(MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.evaluator_name END), 'Not assigned') AS evaluator_2,
    MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.status END)                    AS evaluator_2_status,
    COALESCE(MAX(CASE WHEN sl.slot = 'THIRD'  THEN sl.evaluator_name END), 'Not assigned') AS evaluator_3,
    MAX(CASE WHEN sl.slot = 'THIRD'  THEN sl.status END)                    AS evaluator_3_status,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.evaluator_name END)       AS revaluation_evaluator,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.status END)               AS revaluation_status,
    COUNT(sl.slot)                                                          AS total_evaluators,
    MAX(sl.deadline)                                                        AS deadline
FROM sheets s
JOIN user_attributes stu ON stu.ukid = s.examinee_ukid
LEFT JOIN slots sl       ON sl.answer_sheet_id = s.answer_sheet_id AND sl.rn = 1
GROUP BY
    s.answer_sheet_id, s.examinee_ukid, s.answer_sheet_number,
    s.term, s.exam_name, s.course_code, s.course_name,
    stu.registration_id, stu.f_name, stu.l_name
ORDER BY s.term, s.course_code, stu.registration_id;
