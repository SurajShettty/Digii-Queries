  SELECT 
    t2.id,
    t1.ukid,
    ua.registration_id 'reg_no',
    CONCAT(ua.f_name, ' ', ua.l_name) student_name,
    c.course_code,
    c.course_name,
    d.department_name department,
    t.name AS session,
    ee.name AS exam_name,
    eet.name AS assessment_name,
    eas.name as ems_schedule_name,date(easd.slot_date) as date_of_exam,eass.start_time,eass.end_time,
    t3.attendance_status, ex.semester as semester,ex.year,CASE 
    WHEN eass.start_time IS NULL THEN ''
    WHEN eass.start_time > '12:00:00' THEN 'AN'
    ELSE 'FN' END   as session_AN_FN
FROM
    ems_student_programme_enrollment t1
        LEFT JOIN
    ems_student_course_enrollment t2 ON t2.student_programme_enrollment_id = t1.id
        LEFT JOIN
    term_course tc ON tc.id = t2.term_course_id
        LEFT JOIN
    course c ON c.course_id = tc.course_id
        LEFT JOIN
    term t ON t.id = tc.term_id
        LEFT JOIN
    ems_student_course_assessment_status t3 ON t3.student_course_enrollment_id = t2.id
        LEFT JOIN
    user_attributes ua ON ua.ukid = t1.ukid
left join student_profile sp on sp.ukid = ua.ukid
        LEFT JOIN
    department d ON d.department_id = sp.department_id
        LEFT JOIN
    ems_examination ee ON ee.id = t1.exam_id
        LEFT JOIN
    ems_examination_type eet ON eet.id = t1.exam_type_id
    left join ems_assessment ea on ea.term_course_id = tc.id and ea.exam_type_id = eet.id
    left join ems_assessment_schedule eas on eas.id = ea.assessment_schedule_id
    left join ems_assessment_slot_dates easd on easd.id = ea.slot_date_id
    left join ems_assessment_schedule_slots eass on eass.id = easd.ems_assessment_slot_id
    left join (select
    t1.ukid,t.id as term_id,
    p.system,
    t.acad_year_start,
    sp.year_of_joining,sp.year,
    p.system_count,
    sp.sequence_id,
    CONCAT(p.system," ",((t.acad_year_start - sp.year_of_joining) * p.system_count + sp.sequence_id)) as semester
from
    ems_student_programme_enrollment t1
left join ems_examination t2 on t1.exam_id = t2.id
left join term t on t.id = t2.term_id
left join student_profile sp on t1.ukid = sp.ukid
left join programme p on sp.programme_id = p.programme_id
where sp.year_of_joining <= t.acad_year_start) ex on ex.ukid = t1.ukid and t.id = ex.term_id
WHERE
     t1.exam_id = 2 AND 
    -- t1.exam_type_id = 2 and 
    t3.attendance_status is not  null and
       -- AND t2.term_course_id in (220,255)
        -- 255
        -- AND
        (t1.enrollment_status = 'APPROVED'
        AND t2.enrollment_status = 'ENROLLED')
GROUP BY t1.ukid,tc.id limit 1500;
        
        
        select distinct attendance_status,fairness_status from ems_student_course_assessment_status  limit 1000; 
        where student_course_enrollment_id in (594,598);
        select * from ems_examination_type;
        select * from ems_examination_type