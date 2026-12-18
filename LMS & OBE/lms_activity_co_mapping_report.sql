/*
  LMS Activity & CO Mapping Report (term-wise, subject-wise)
  Lists every Quiz, Assignment and Activity per class with creator, mode and CO-mapped status.

  Mode
    LMS                         -> created in LMS as an assignment / activity / quiz
    Offline/Direct Component    -> class_assessment added directly in the gradebook
                                   (not backed by any assignment, quiz or discussion)

  CO Mapped = Yes when at least one active CO mapping exists:
    Assignment / Activity -> obe_assignment_course_outcomes   (or on its gradebook assessment)
    Quiz                  -> EVERY question must have a CO mapping; if even one question is
                             unmapped the quiz shows No.
                               Classic quiz       -> obe_quiz_course_outcomes (is_deleted = 0)
                               Questionnaire quiz -> questionnaire_question_course_outcome
                             Comprehension parents are skipped (their sub-questions count).
                             Quizzes with no questions fall back to the gradebook assessment mapping.
    Direct Component      -> obe_class_assessment_course_outcomes

  Notes
    - Drafts and deleted items are excluded.
    - Direct components have no creator column, so "Created By" shows the class faculty.
    - Subject / Course Code come from the term's course_version, falling back to
      the default course_version, then course, then term_course.
    - All timestamps converted from UTC to IST.
    - Terms: only the current term(s) and terms that ended within the last 200 days.
      To narrow to one term, uncomment the AND x.term_id line at the bottom.
*/
SELECT
    x.term_name                                                            AS `Term`,
    x.activity_type                                                         AS `Activity Type`,
    x.activity_name                                                         AS `Activity Name`,
    DATE_FORMAT(CONVERT_TZ(x.created_ts, '+00:00', '+05:30'), '%d-%b-%Y %h:%i %p') AS `Creation Date & Time`,
    DATE_FORMAT(CONVERT_TZ(x.start_ts,   '+00:00', '+05:30'), '%d-%b-%Y %h:%i %p') AS `Activity Start Date & Time`,
    DATE_FORMAT(CONVERT_TZ(x.end_ts,     '+00:00', '+05:30'), '%d-%b-%Y %h:%i %p') AS `Activity End Date & Time`,
    x.subject                                                               AS `Subject`,
    x.course_code                                                           AS `Course Code`,
    x.created_by                                                            AS `Created By`,
    x.mode                                                                  AS `Mode`,
    IF(x.co_count > 0, 'Yes', 'No')                                         AS `CO Mapped`
FROM (
    /* ---------- Assignments & Activities (LMS) ---------- */
    SELECT
        cl.term_id,
        t.name                                                   AS term_name,
        IF(a.source_type = 'ACTIVITY', 'Activity', 'Assignment') AS activity_type,
        a.name                                                   AS activity_name,
        a.created_timestamp                                      AS created_ts,
        COALESCE(a.start_date, a.publish_datetime)               AS start_ts,
        a.due_date                                               AS end_ts,
        COALESCE(cv.course_name, dcv.course_name, c.course_name, tc.course_name) AS subject,
        COALESCE(cv.course_code, dcv.course_code, c.course_code, tc.course_code) AS course_code,
        TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''), NULLIF(TRIM(ua.m_name), ''), NULLIF(TRIM(ua.l_name), '')))    AS created_by,
        'LMS'                                                    AS mode,
        (SELECT COUNT(*) FROM obe_assignment_course_outcomes o
          WHERE o.assignment_id = a.id AND o.is_deleted = 0)
      + (SELECT COUNT(*) FROM obe_class_assessment_course_outcomes o
          WHERE o.assessment_id = a.assessment_id AND o.is_deleted = 0) AS co_count
    FROM assignment a
    JOIN class cl            ON cl.id = a.class_id
    JOIN term t              ON t.id = cl.term_id
    LEFT JOIN course c       ON c.course_id = cl.course_id
    LEFT JOIN term_course tc ON tc.term_id = cl.term_id AND tc.course_id = cl.course_id
    LEFT JOIN course_version cv  ON cv.id = tc.course_version_id
    LEFT JOIN course_version dcv ON dcv.course_id = cl.course_id AND dcv.is_default = 1
    LEFT JOIN user_attributes ua ON ua.ukid = a.creator_ukid
    WHERE a.is_deleted = 0
      AND a.is_draft = 0

    UNION ALL

    /* ---------- Quizzes (LMS) ---------- */
    SELECT
        cl.term_id,
        t.name,
        'Quiz',
        q.title,
        q.created_timestamp,
        COALESCE(q.quiz_start_time, q.publish_datetime),
        COALESCE(q.quiz_end_time, q.deadline_datetime),
        COALESCE(cv.course_name, dcv.course_name, c.course_name, tc.course_name),
        COALESCE(cv.course_code, dcv.course_code, c.course_code, tc.course_code),
        TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''), NULLIF(TRIM(ua.m_name), ''), NULLIF(TRIM(ua.l_name), ''))),
        'LMS',
        CASE
            WHEN qc.q_total > 0 THEN IF(qc.q_unmapped = 0, 1, 0)   -- every question must carry a CO
            ELSE (SELECT COUNT(*) FROM obe_class_assessment_course_outcomes o
                   WHERE o.assessment_id = q.assessment_id AND o.is_deleted = 0)
        END
    FROM classroom_quiz q
    LEFT JOIN (
        /* per-quiz question totals and how many have no active CO mapping */
        SELECT qs.quiz_id,
               COUNT(*)                         AS q_total,
               SUM(qs.has_co = 0)               AS q_unmapped
        FROM (
            /* classic quiz questions */
            SELECT qq.quiz_id,
                   EXISTS (SELECT 1 FROM obe_quiz_course_outcomes o
                            WHERE o.classroom_quiz_question_id = qq.id AND o.is_deleted = 0) AS has_co
            FROM classroom_quiz_question qq
            WHERE COALESCE(qq.is_parent, 0) = 0              -- skip comprehension parent containers

            UNION ALL

            /* questionnaire quiz questions */
            SELECT cqq.classroom_quiz_id,
                   EXISTS (SELECT 1 FROM questionnaire_question_course_outcome o
                            WHERE o.questionnaire_question_id = qnq.id)
            FROM classroom_quiz_questionnaire cqq
            JOIN questionnaire_question qnq ON qnq.questionnaire_id = cqq.questionnaire_id
            WHERE qnq.deleted_at IS NULL
              AND NOT EXISTS (SELECT 1 FROM questionnaire_question ch
                               WHERE ch.parent_question_id = qnq.id AND ch.deleted_at IS NULL)
        ) qs
        GROUP BY qs.quiz_id
    ) qc ON qc.quiz_id = q.id
    JOIN class cl            ON cl.id = q.class_id
    JOIN term t              ON t.id = cl.term_id
    LEFT JOIN course c       ON c.course_id = cl.course_id
    LEFT JOIN term_course tc ON tc.term_id = cl.term_id AND tc.course_id = cl.course_id
    LEFT JOIN course_version cv  ON cv.id = tc.course_version_id
    LEFT JOIN course_version dcv ON dcv.course_id = cl.course_id AND dcv.is_default = 1
    LEFT JOIN user_attributes ua ON ua.ukid = q.creator_ukid
    WHERE q.is_deleted = 0
      AND q.is_draft = 0
      AND q.parent_classroom_quiz_id IS NULL      -- skip group-quiz children

    UNION ALL

    /* ---------- Offline / Direct Components (gradebook) ---------- */
    SELECT
        cl.term_id,
        t.name,
        'Direct Component',
        ca.name,
        ca.created_timestamp,
        NULL,
        NULL,
        COALESCE(cv.course_name, dcv.course_name, c.course_name, tc.course_name),
        COALESCE(cv.course_code, dcv.course_code, c.course_code, tc.course_code),
        fac.faculty_names,
        'Offline/Direct Component',
        (SELECT COUNT(*) FROM obe_class_assessment_course_outcomes o
          WHERE o.assessment_id = ca.id AND o.is_deleted = 0)
    FROM class_assessment ca
    JOIN class cl            ON cl.id = ca.class_id
    JOIN term t              ON t.id = cl.term_id
    LEFT JOIN course c       ON c.course_id = cl.course_id
    LEFT JOIN term_course tc ON tc.term_id = cl.term_id AND tc.course_id = cl.course_id
    LEFT JOIN course_version cv  ON cv.id = tc.course_version_id
    LEFT JOIN course_version dcv ON dcv.course_id = cl.course_id AND dcv.is_default = 1
    LEFT JOIN (
        SELECT cf.class_id,
               GROUP_CONCAT(DISTINCT TRIM(CONCAT_WS(' ', NULLIF(TRIM(ua.f_name), ''), NULLIF(TRIM(ua.m_name), ''), NULLIF(TRIM(ua.l_name), ''))) SEPARATOR ', ') AS faculty_names
        FROM class_faculty cf
        JOIN user_attributes ua ON ua.ukid = cf.faculty_id
        WHERE cf.is_substitute = 0
        GROUP BY cf.class_id
    ) fac ON fac.class_id = ca.class_id
    WHERE NOT EXISTS (SELECT 1 FROM assignment a          WHERE a.assessment_id = ca.id)
      AND NOT EXISTS (SELECT 1 FROM classroom_quiz q      WHERE q.assessment_id = ca.id)
      AND NOT EXISTS (SELECT 1 FROM classroom_discussion d WHERE d.assessment_id = ca.id)
) x
JOIN term t ON t.id = x.term_id
WHERE
    ((t.starts <= current_date AND t.ends >= current_date) OR
     (t.ends < current_date AND t.ends >= current_date - interval '200' day))
-- AND x.term_id = 35
ORDER BY x.term_name, x.subject, x.created_ts, x.activity_name;
