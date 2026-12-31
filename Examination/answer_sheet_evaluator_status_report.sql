-- Module: Examination (EMS) — Answer sheet evaluator status
-- One row per student answer sheet: Exam Date/Shift/Time | Student | Course | Answer Sheet No | Evaluator 1-3 + Revaluation with Status | Deadline
-- Evaluator data comes from ems_answer_sheet_evaluator_slot (one row per evaluator slot on an answer sheet):
--   slot = FIRST / SECOND / THIRD / REVALUATION decides which Evaluator column a person goes in.
--   If a slot was assigned more than once (re-assignment), the latest row (highest id) is shown.
-- A sheet with no evaluator in a slot shows 'Not assigned' in that slot's column.
-- Assigned at = slot row created_at. Time taken = completed_at - created_at (elapsed hours, not active marking time).
-- PDF = scanned copy (physical_answer_sheet_id -> media_object); its upload time is media_object.last_modified.
--   Uploader = user id in the file path (.../user-<ukid>/...), else media_object.modified_by (often NULL on older files).
-- Student publish dates come from the most recently published slot on the sheet (copy_view_published_at / copy_view_visible_until).
-- Date-wise copies evaluated per evaluator: see evaluator_datewise_copies_evaluated_report.sql
-- Put exam / course / term filters INSIDE the CTE so only the needed answer sheets are read and grouped.

WITH sheets AS (
    SELECT
        eas.id          AS answer_sheet_id,
        eas.examinee_ukid,
        eas.answer_sheet_number,
        mo.last_modified AS pdf_uploaded_at,
        CASE
            WHEN eas.physical_answer_sheet_id IS NULL THEN 'Not uploaded'
            WHEN mo.is_uploaded = 1                   THEN 'Uploaded'
            ELSE 'Upload incomplete'
        END             AS pdf_uploaded_status,
        CASE
            WHEN mo.media_location LIKE '%/user-%'
                THEN CAST(SUBSTRING_INDEX(SUBSTRING_INDEX(mo.media_location, '/user-', -1), '/', 1) AS UNSIGNED)
            ELSE mo.modified_by
        END             AS pdf_uploader_ukid,
        t.name          AS term,
        esch.name       AS exam_name,
        crs.course_code,
        cv.course_name,
        COALESCE(DATE(ema.start_datetime), DATE(easd.slot_date))   AS exam_date,
        eass.slot_name                                             AS exam_shift,
        COALESCE(TIME(ema.start_datetime), eass.start_time)        AS exam_start_time,
        COALESCE(TIME(ema.closing_datetime), eass.end_time)        AS exam_end_time
    FROM ems_assessment_answer_sheet eas
    JOIN ems_assessment_question_paper eaqp ON eaqp.id = eas.question_paper_id
    JOIN ems_assessment ema                 ON ema.id = eaqp.assessment_id
    LEFT JOIN ems_assessment_schedule esch  ON esch.id = ema.assessment_schedule_id
    LEFT JOIN ems_assessment_slot_dates easd     ON easd.id = ema.slot_date_id
    LEFT JOIN ems_assessment_schedule_slots eass ON eass.id = easd.ems_assessment_slot_id
    LEFT JOIN media_object mo               ON mo.media_id = eas.physical_answer_sheet_id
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
        sl.created_at   AS assigned_at,
        sl.completed_at,
        ROUND(TIMESTAMPDIFF(MINUTE, sl.created_at, sl.completed_at) / 60, 2) AS hours_taken,
        sl.copy_view_published_at,
        sl.copy_view_visible_until,
        -- NULL-safe label: CONCAT() returns NULL if ANY part is NULL (faculty usually have no registration_id)
        CASE
            WHEN ev.ukid IS NULL THEN CONCAT('Unknown user (', sl.evaluator_ukid, ')')
            ELSE CONCAT(CONCAT_WS(' ', ev.f_name, ev.l_name),
                        IFNULL(CONCAT(' (', ev.registration_id, ')'), ''))
        END AS evaluator_name,
        ROW_NUMBER() OVER (PARTITION BY sl.answer_sheet_id, sl.slot ORDER BY sl.id DESC) AS rn,
        ROW_NUMBER() OVER (PARTITION BY sl.answer_sheet_id
                           ORDER BY sl.copy_view_published_at DESC, sl.id DESC) AS publish_rn
    FROM ems_answer_sheet_evaluator_slot sl
    JOIN sheets s                ON s.answer_sheet_id = sl.answer_sheet_id
    LEFT JOIN user_attributes ev ON ev.ukid = sl.evaluator_ukid
)
SELECT
    s.term,
    s.exam_name,
    s.exam_date,
    s.exam_shift,
    s.exam_start_time,
    s.exam_end_time,
    stu.registration_id                                                     AS student_reg_id,
    TRIM(CONCAT_WS(' ', stu.f_name, stu.l_name))                            AS student_name,
    s.course_code,
    s.course_name,
    s.answer_sheet_number,
    s.pdf_uploaded_status,
    s.pdf_uploaded_at,
    CASE
        WHEN s.pdf_uploader_ukid IS NULL THEN NULL
        WHEN up.ukid IS NULL THEN CONCAT('Unknown user (', s.pdf_uploader_ukid, ')')
        ELSE CONCAT(CONCAT_WS(' ', up.f_name, up.l_name),
                    IFNULL(CONCAT(' (', up.registration_id, ')'), ''))
    END                                                                     AS pdf_uploaded_by,
    COALESCE(MAX(CASE WHEN sl.slot = 'FIRST'  THEN sl.evaluator_name END), 'Not assigned') AS evaluator_1,
    MAX(CASE WHEN sl.slot = 'FIRST'  THEN sl.status END)                    AS evaluator_1_status,
    MAX(CASE WHEN sl.slot = 'FIRST' THEN sl.assigned_at END) AS evaluator_1_assigned_at,
    MAX(CASE WHEN sl.slot = 'FIRST' THEN sl.completed_at END) AS evaluator_1_completed_at,
    MAX(CASE WHEN sl.slot = 'FIRST' THEN sl.hours_taken END) AS evaluator_1_hours_taken,
    COALESCE(MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.evaluator_name END), 'Not assigned') AS evaluator_2,
    MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.status END)                    AS evaluator_2_status,
    MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.assigned_at END) AS evaluator_2_assigned_at,
    MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.completed_at END) AS evaluator_2_completed_at,
    MAX(CASE WHEN sl.slot = 'SECOND' THEN sl.hours_taken END) AS evaluator_2_hours_taken,
    COALESCE(MAX(CASE WHEN sl.slot = 'THIRD'  THEN sl.evaluator_name END), 'Not assigned') AS evaluator_3,
    MAX(CASE WHEN sl.slot = 'THIRD'  THEN sl.status END)                    AS evaluator_3_status,
    MAX(CASE WHEN sl.slot = 'THIRD' THEN sl.assigned_at END) AS evaluator_3_assigned_at,
    MAX(CASE WHEN sl.slot = 'THIRD' THEN sl.completed_at END) AS evaluator_3_completed_at,
    MAX(CASE WHEN sl.slot = 'THIRD' THEN sl.hours_taken END) AS evaluator_3_hours_taken,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.evaluator_name END)       AS revaluation_evaluator,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.status END)               AS revaluation_status,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.assigned_at END) AS revaluation_assigned_at,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.completed_at END) AS revaluation_completed_at,
    MAX(CASE WHEN sl.slot = 'REVALUATION' THEN sl.hours_taken END) AS revaluation_hours_taken,
    COUNT(sl.slot)                                                          AS total_evaluators,
    MAX(sl.deadline)                                                        AS deadline,
    MAX(pub.copy_view_published_at)                                         AS student_publish_at,
    MAX(pub.copy_view_visible_until)                                        AS student_publish_end_at
FROM sheets s
JOIN user_attributes stu ON stu.ukid = s.examinee_ukid
LEFT JOIN user_attributes up ON up.ukid = s.pdf_uploader_ukid
LEFT JOIN slots sl       ON sl.answer_sheet_id = s.answer_sheet_id AND sl.rn = 1
LEFT JOIN slots pub      ON pub.answer_sheet_id = s.answer_sheet_id AND pub.publish_rn = 1
GROUP BY
    s.answer_sheet_id, s.examinee_ukid, s.answer_sheet_number,
    s.pdf_uploaded_status, s.pdf_uploaded_at, s.pdf_uploader_ukid,
    up.ukid, up.f_name, up.l_name, up.registration_id,
    s.term, s.exam_name, s.course_code, s.course_name,
    s.exam_date, s.exam_shift, s.exam_start_time, s.exam_end_time,
    stu.registration_id, stu.f_name, stu.l_name
ORDER BY s.term, s.course_code, stu.registration_id;
