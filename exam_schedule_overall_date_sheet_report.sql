WITH venue_alloc AS (            -- one row per assessment + venue
    SELECT
        eavm.assessment_id,
        eavm.assessment_venue_infrastructure_id AS avi_id,
        iv.name AS venue,
        SUM(COALESCE(eavm.student_count, 0)) AS students_allocated
    FROM ems_assessment_venue_mapping eavm
    LEFT JOIN ems_assessment_venue_infrastructure eavii
        ON eavii.id = eavm.assessment_venue_infrastructure_id
    LEFT JOIN infrastructure_version iv
        ON iv.id = eavii.infrastructure_id
    GROUP BY eavm.assessment_id, eavm.assessment_venue_infrastructure_id, iv.name
),
invig AS (                       -- invigilators per venue + slot date
    SELECT
        eaim.assessment_venue_infrastructure_id AS avi_id,
        eaim.assessment_slot_date_id,
        COUNT(*) AS invigilator_count,
        GROUP_CONCAT(CONCAT_WS(' ', uax.f_name, uax.m_name, uax.l_name)
                     ORDER BY eaim.faculty_ukid SEPARATOR ', ') AS invigilator_name,
        GROUP_CONCAT(uax.registration_id
                     ORDER BY eaim.faculty_ukid SEPARATOR ', ') AS invigilator_registration_id,
        GROUP_CONCAT(a.email
                     ORDER BY eaim.faculty_ukid SEPARATOR ', ') AS invigilator_email
    FROM ems_assessment_invigilator_mapping eaim
    LEFT JOIN user_attributes uax ON uax.ukid = eaim.faculty_ukid
    LEFT JOIN authenticator a     ON a.ukid = uax.ukid
    GROUP BY eaim.assessment_venue_infrastructure_id, eaim.assessment_slot_date_id
),
venue_rollup AS (                -- assessment-level totals across venues
    SELECT
        va.assessment_id,
        SUM(va.students_allocated) AS total_students_allocated,
        COUNT(*)                   AS total_venues,
        COUNT(inv.avi_id)          AS venues_with_invigilator
    FROM venue_alloc va
    JOIN ems_assessment ea ON ea.id = va.assessment_id
    LEFT JOIN invig inv
        ON inv.avi_id = va.avi_id
        AND inv.assessment_slot_date_id = ea.slot_date_id
    GROUP BY va.assessment_id
),
seating AS (                     -- per assessment
    SELECT
        assessment_id,
        COUNT(*)                AS total_students,
        COUNT(venue_seating_id) AS seated_students
    FROM ems_assessment_student
    GROUP BY assessment_id
)
SELECT
    t.id AS term_id,
    t.name AS term_name,
    tc.id AS term_course_id,
    co.course_code,
    cov.course_name,
    eet.id AS exam_type_id,
    eet.name AS assessment_name,
    IF(ea.online = 1, 'online', 'offline') AS exam_type,
    DATE(ea.start_datetime) AS start_date,
    DAYNAME(ea.start_datetime) AS start_day_name,
    eass.slot_name,
    TIME(ea.start_datetime) AS start_time,
    TIME(ea.closing_datetime) AS end_time,
    ea.duration,
    CASE
        WHEN COALESCE(vr.total_students_allocated, 0) = 0 THEN 'NOT_ALLOCATED'
        WHEN vr.total_students_allocated >= COALESCE(s.total_students, 0) THEN 'FULLY_ALLOCATED'
        ELSE 'PARTIALLY_ALLOCATED'
    END AS venue_status,
    va.venue,
    va.students_allocated,
    CASE
        WHEN COALESCE(vr.venues_with_invigilator, 0) = 0 THEN 'NOT_ALLOCATED'
        WHEN vr.venues_with_invigilator = vr.total_venues THEN 'FULLY_ALLOCATED'
        ELSE 'PARTIALLY_ALLOCATED'
    END AS invigilator_status,
    inv.invigilator_name,
    inv.invigilator_registration_id,
    inv.invigilator_email,
    CASE
        WHEN COALESCE(s.seated_students, 0) = 0 THEN 'NOT_ALLOCATED'
        WHEN s.seated_students >= s.total_students THEN 'FULLY_ALLOCATED'
        ELSE 'PARTIALLY_ALLOCATED'
    END AS seating_status
FROM ems_assessment ea
LEFT JOIN venue_alloc va  ON va.assessment_id = ea.id
LEFT JOIN invig inv
    ON inv.avi_id = va.avi_id
    AND inv.assessment_slot_date_id = ea.slot_date_id
LEFT JOIN venue_rollup vr ON vr.assessment_id = ea.id
LEFT JOIN seating s       ON s.assessment_id = ea.id
LEFT JOIN term_course tc  ON tc.id = ea.term_course_id
LEFT JOIN course_version cov ON cov.id = tc.course_version_id
LEFT JOIN course co       ON co.course_id = cov.course_id
LEFT JOIN term t          ON t.id = tc.term_id
LEFT JOIN ems_examination_type eet ON eet.id = ea.exam_type_id
LEFT JOIN ems_assessment_slot_dates easd ON easd.id = ea.slot_date_id
LEFT JOIN ems_assessment_schedule_slots eass ON eass.id = easd.ems_assessment_slot_id
WHERE cov.course_code = 'UGMGT101N'
ORDER BY ea.start_datetime, va.venue;
