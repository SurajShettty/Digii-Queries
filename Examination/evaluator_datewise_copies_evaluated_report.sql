-- Module: Examination (EMS) — Date-wise copies evaluated per evaluator
-- One row per evaluation date x evaluator x exam x course x slot, with the number of copies completed that day.
-- Date = ems_answer_sheet_evaluator_slot.completed_at. Only COMPLETED evaluations are counted, so dates with none do not appear.
-- A copy marked by two evaluators counts once for each of them.

SELECT
    DATE(sl.completed_at)                       AS evaluation_date,
    ev.registration_id                          AS evaluator_reg_id,
    COALESCE(NULLIF(TRIM(CONCAT_WS(' ', ev.f_name, ev.l_name)), ''),
             CONCAT('Unknown user (', sl.evaluator_ukid, ')')) AS evaluator_name,
    t.name                                      AS term,
    esch.name                                   AS exam_name,
    crs.course_code,
    cv.course_name,
    sl.slot                                     AS evaluator_slot,
    COUNT(DISTINCT sl.answer_sheet_id)          AS copies_evaluated
FROM ems_answer_sheet_evaluator_slot sl
JOIN ems_assessment_answer_sheet eas    ON eas.id = sl.answer_sheet_id
JOIN ems_assessment_question_paper eaqp ON eaqp.id = eas.question_paper_id
JOIN ems_assessment ema                 ON ema.id = eaqp.assessment_id
LEFT JOIN ems_assessment_schedule esch  ON esch.id = ema.assessment_schedule_id
JOIN term_course tc                     ON tc.id = ema.term_course_id
LEFT JOIN term t                        ON t.id = tc.term_id
LEFT JOIN course_version cv             ON cv.id = tc.course_version_id
LEFT JOIN course crs                    ON crs.course_id = cv.course_id
LEFT JOIN user_attributes ev            ON ev.ukid = sl.evaluator_ukid
WHERE sl.status = 'COMPLETED'
  AND sl.completed_at IS NOT NULL
  -- current terms + terms that ended in the last 30 days
  AND ((t.starts <= CURRENT_DATE AND t.ends >= CURRENT_DATE)
    OR (t.ends < CURRENT_DATE AND t.ends >= CURRENT_DATE - INTERVAL '30' DAY))
--   AND esch.name = '<exam name>'
--   AND crs.course_code = '<course code>'
GROUP BY
    DATE(sl.completed_at), sl.evaluator_ukid, ev.registration_id, ev.f_name, ev.l_name,
    t.id, t.name, esch.id, esch.name, crs.course_code, cv.course_name, sl.slot
ORDER BY evaluation_date, evaluator_name, exam_name, crs.course_code;
