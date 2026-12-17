-- Module: Examination (EMS) — Online exam student response report
-- One row per student x question: student details, exam details, and the answer the
-- student submitted for that question in the online exam (with marks awarded).
-- Students on the class roster who never opened / submitted the exam come out as a
-- single row with response_status = 'NOT_ATTEMPTED' (question columns NULL).
--
-- Filters (edit the params CTE + the course list in `exam`):
--   Term       : RU Odd Semester AY 2026-27
--   Course     : RU-200-17-00005            <- subject-wise filter, add more codes to the IN list
--   Exam date  : 09-12-2026
--   Slot       : cdc -1                     (matched ignoring case and spaces)
--   Exam type  : CT-2

WITH params AS (
    SELECT
        'RU Odd Semester AY 2026-27' AS term_name,
        DATE('2026-12-09')           AS exam_date,
        'cdc-1'                      AS slot_name,   -- compared with spaces removed
        'CT-2'                       AS exam_type
),
exam AS (                        -- the online assessment(s) matching the filters
    SELECT
        ema.id                   AS assessment_id,
        tc.id                    AS term_course_id,
        tc.term_id,
        tc.course_id,
        t.name                   AS term_name,
        crs.course_code,
        cv.course_name,
        esch.name                AS schedule_name,
        eet.name                 AS exam_type,
        DATE(ema.start_datetime) AS exam_date,
        eass.slot_name,
        TIME(ema.start_datetime) AS start_time,
        TIME(ema.closing_datetime) AS end_time
    FROM ems_assessment ema
    JOIN term_course tc                           ON tc.id = ema.term_course_id
    JOIN term t                                   ON t.id = tc.term_id
    JOIN course_version cv                        ON cv.id = tc.course_version_id
    JOIN course crs                               ON crs.course_id = cv.course_id
    LEFT JOIN ems_assessment_schedule esch        ON esch.id = ema.assessment_schedule_id
    LEFT JOIN ems_examination_type eet            ON eet.id = ema.exam_type_id
    LEFT JOIN ems_assessment_slot_dates easd      ON easd.id = ema.slot_date_id
    LEFT JOIN ems_assessment_schedule_slots eass  ON eass.id = easd.ems_assessment_slot_id
    CROSS JOIN params p
    WHERE ema.online = 1
      AND t.name = p.term_name
      AND crs.course_code IN ('RU-200-17-00005')
      AND DATE(ema.start_datetime) = p.exam_date
      AND REPLACE(LOWER(eass.slot_name), ' ', '') = REPLACE(LOWER(p.slot_name), ' ', '')
      AND eet.name = p.exam_type
),
roster AS (                      -- every student registered for the course in that term
    SELECT DISTINCT e.assessment_id, cs.ukid
    FROM exam e
    JOIN class cl         ON cl.course_id = e.course_id AND cl.term_id = e.term_id
    JOIN class_student cs ON cs.class_id = cl.id
),
attempt AS (                     -- the student's latest submitted response for the exam
    SELECT *
    FROM (
        SELECT
            e.assessment_id,
            eas.examinee_ukid        AS ukid,
            eas.answer_sheet_number,
            eas.status               AS answer_sheet_status,
            qr.id                    AS response_id,
            qr.questionnaire_id,
            qr.attempt_no,
            eaqps.set_label,
            ROW_NUMBER() OVER (
                PARTITION BY e.assessment_id, eas.examinee_ukid
                ORDER BY qr.attempt_no DESC, qr.id DESC
            ) AS rn
        FROM exam e
        JOIN ems_assessment_question_paper eaqp     ON eaqp.assessment_id = e.assessment_id
        JOIN ems_assessment_answer_sheet eas        ON eas.question_paper_id = eaqp.id
        JOIN questionnaire_response qr              ON qr.entity_id = eas.id
                                                   AND qr.entity_name = 'EXAM_ANSWER_SHEET'
                                                   AND qr.student_ukid = eas.examinee_ukid
        LEFT JOIN ems_assessment_question_paper_set eaqps
                                                    ON eaqps.question_paper_id = eaqp.id
                                                   AND eaqps.questionnaire_id = qr.questionnaire_id
    ) x
    WHERE x.rn = 1
),
resp AS (                        -- one row per response x question, answers decoded to text
    SELECT
        qqr.questionnaire_response_id,
        qqr.question_id,
        MAX(qqr.marks) AS response_marks,
        NULLIF(CONVERT(GROUP_CONCAT(DISTINCT qqo.`option`
               ORDER BY qqo.id SEPARATOR ' | ') USING UTF8MB4), '') AS selected_options,
        NULLIF(CONVERT(GROUP_CONCAT(DISTINCT qqr.content
               SEPARATOR ' | ') USING UTF8MB4), '')                 AS content_text,
        NULLIF(CONVERT(GROUP_CONCAT(DISTINCT CASE
               WHEN qqmvr.response_value IS NOT NULL
                    THEN CONCAT(COALESCE(CAST(sq.blank_number AS CHAR), CAST(sq.id AS CHAR)), ': ', qqmvr.response_value)
               WHEN qqmvr.option_id IS NOT NULL
                    THEN CONVERT(mvr_opt.`option` USING UTF8MB4)
               WHEN qqmvr.mtf_answer_id IS NOT NULL
                    THEN CONCAT(COALESCE(sq.mtf_question, ''), ' -> ', COALESCE(mtfa.mtf_answer, ''))
               END ORDER BY qqmvr.sub_question_id, qqmvr.id SEPARATOR ' | ') USING UTF8MB4), '') AS multi_value_response
    FROM attempt at
    JOIN questionnaire_question_response qqr                ON qqr.questionnaire_response_id = at.response_id
                                                           AND qqr.is_deleted = 0
    LEFT JOIN questionnaire_question_option qqo             ON qqo.id = qqr.option_id
    LEFT JOIN questionnaire_question_multi_value_response qqmvr
                                                            ON qqmvr.questionnaire_question_response_id = qqr.id
    LEFT JOIN questionnaire_question_option mvr_opt         ON mvr_opt.id = qqmvr.option_id
    LEFT JOIN questionnaire_question_sub_question sq        ON sq.id = qqmvr.sub_question_id
    LEFT JOIN questionnaire_question_mtf_answer mtfa        ON mtfa.id = qqmvr.mtf_answer_id
    GROUP BY qqr.questionnaire_response_id, qqr.question_id
)
SELECT
    e.term_name,
    e.course_code,
    e.course_name,
    e.schedule_name,
    e.exam_type,
    e.exam_date,
    e.slot_name,
    e.start_time,
    e.end_time,
    ua.registration_id                                   AS enrollment_number,
    CONCAT_WS(' ', ua.f_name, NULLIF(ua.m_name, ''), ua.l_name) AS student_name,
    a.email                                              AS student_email,
    r.ukid                                               AS student_ukid,
    at.answer_sheet_number,
    at.set_label                                         AS question_paper_set,
    at.attempt_no,
    qs.title                                             AS section_title,
    qq.sequence_label                                    AS question_number,
    qq.question,
    qq.question_type,
    qq.maximum_marks,
    COALESCE(rs.multi_value_response, rs.selected_options, rs.content_text) AS student_response,
    rs.response_marks                                    AS marks_awarded,
    CASE
        WHEN at.response_id IS NULL THEN 'NOT_ATTEMPTED'
        WHEN rs.question_id IS NULL THEN 'NOT_ANSWERED'
        ELSE 'ANSWERED'
    END                                                  AS response_status,
    at.answer_sheet_status
FROM exam e
JOIN roster r                       ON r.assessment_id = e.assessment_id
JOIN user_attributes ua             ON ua.ukid = r.ukid
LEFT JOIN authenticator a           ON a.ukid = r.ukid
LEFT JOIN attempt at                ON at.assessment_id = e.assessment_id AND at.ukid = r.ukid
LEFT JOIN questionnaire_question qq ON qq.questionnaire_id = at.questionnaire_id
                                   AND qq.deleted_at IS NULL
LEFT JOIN questionnaire_section qs  ON qs.id = qq.section_id
LEFT JOIN resp rs                   ON rs.questionnaire_response_id = at.response_id
                                   AND rs.question_id = qq.id
ORDER BY e.course_code, ua.registration_id, qs.id, qq.sequence_label;
