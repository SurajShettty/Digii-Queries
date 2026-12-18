-- Module: EMS / Assessment — Invigilator mapping report
-- One row per exam date/slot x venue, with the schedule, the courses being
-- written in that venue during the slot, students allocated, and all invigilators
-- assigned to that venue+slot listed comma-separated in a single row.
-- Filter: set the schedule ids and/or the date range in the params CTE.

WITH params AS (
    SELECT
        DATE('2026-12-01') AS from_date,
        DATE('2026-12-31') AS to_date
),
venue_exams AS (                 -- courses + students per venue per slot date
    SELECT
        eavm.assessment_venue_infrastructure_id AS avi_id,
        ea.slot_date_id,
        GROUP_CONCAT(DISTINCT t.name ORDER BY t.name SEPARATOR ', ') AS term_name,
        GROUP_CONCAT(DISTINCT CONCAT(co.course_code, ' - ', cov.course_name)
                     ORDER BY co.course_code SEPARATOR ' | ') AS courses,
        GROUP_CONCAT(DISTINCT eet.name SEPARATOR ', ')       AS exam_types,
        SUM(COALESCE(eavm.student_count, 0))                 AS students_allocated
    FROM ems_assessment_venue_mapping eavm
    JOIN ems_assessment ea              ON ea.id = eavm.assessment_id
    LEFT JOIN term_course tc            ON tc.id = ea.term_course_id
    LEFT JOIN term t                    ON t.id = tc.term_id
    LEFT JOIN course_version cov        ON cov.id = tc.course_version_id
    LEFT JOIN course co                 ON co.course_id = cov.course_id
    LEFT JOIN ems_examination_type eet  ON eet.id = ea.exam_type_id
    GROUP BY eavm.assessment_venue_infrastructure_id, ea.slot_date_id
),
duties AS (
    SELECT
        eaim.id                                   AS mapping_id,
        eaim.faculty_ukid,
        eaim.assessment_slot_date_id,
        eaim.assessment_venue_infrastructure_id   AS avi_id,
        DATE(easd.slot_date)                      AS exam_date,
        eass.slot_name,
        eass.start_time                           AS slot_start_time,
        eass.end_time                             AS slot_end_time,
        eas.id                                    AS schedule_id,
        eas.name                                  AS schedule_name,
        iv.name                                   AS venue,
        eavi.capacity                             AS venue_capacity
    FROM ems_assessment_invigilator_mapping eaim
    JOIN ems_assessment_slot_dates easd               ON easd.id = eaim.assessment_slot_date_id
    LEFT JOIN ems_assessment_schedule_slots eass      ON eass.id = easd.ems_assessment_slot_id
    LEFT JOIN ems_assessment_venue_infrastructure eavi ON eavi.id = eaim.assessment_venue_infrastructure_id
    LEFT JOIN ems_assessment_schedule eas             ON eas.id = eavi.ems_assessment_schedule_id
    LEFT JOIN infrastructure_version iv               ON iv.id = eavi.infrastructure_id
    CROSS JOIN params p
    WHERE DATE(easd.slot_date) BETWEEN p.from_date AND p.to_date
      -- AND eas.id IN (0)        -- optional: restrict to specific assessment schedules
)
SELECT
    ve.term_name,
    d.schedule_id,
    d.schedule_name,
    d.exam_date,
    DAYNAME(d.exam_date)                                   AS exam_day,
    d.slot_name,
    d.slot_start_time,
    d.slot_end_time,
    d.venue,
    d.venue_capacity,
    ve.students_allocated,
    ve.exam_types,
    ve.courses,
    COUNT(DISTINCT d.faculty_ukid)                         AS invigilator_count,
    GROUP_CONCAT(ua.registration_id
                 ORDER BY ua.f_name, ua.l_name SEPARATOR ', ') AS invigilator_registration_ids,
    GROUP_CONCAT(CONCAT_WS(' ', ua.f_name, NULLIF(ua.m_name, ''), ua.l_name)
                 ORDER BY ua.f_name, ua.l_name SEPARATOR ', ') AS invigilator_names,
    GROUP_CONCAT(a.email
                 ORDER BY ua.f_name, ua.l_name SEPARATOR ', ') AS invigilator_emails
FROM duties d
LEFT JOIN venue_exams ve
       ON ve.avi_id = d.avi_id
      AND ve.slot_date_id = d.assessment_slot_date_id
LEFT JOIN user_attributes ua ON ua.ukid = d.faculty_ukid
LEFT JOIN authenticator a    ON a.ukid = d.faculty_ukid
GROUP BY
    d.avi_id, d.assessment_slot_date_id,
    d.schedule_id, d.schedule_name, d.exam_date, d.slot_name,
    d.slot_start_time, d.slot_end_time, d.venue, d.venue_capacity,
    ve.term_name, ve.students_allocated, ve.exam_types, ve.courses
ORDER BY d.exam_date, d.slot_start_time, d.venue;
