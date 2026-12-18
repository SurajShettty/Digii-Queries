-- Programme Intake & Student Count Report
-- One row per programme per intake (programme_batch_intake), with the faculty hierarchy
-- of the owning department and the number of students admitted/mapped to that intake.
--
-- Faculty Name (Hierarchy): department.parent_entity_id walked up institution_entity
--                           (up to 4 levels), printed top-down, e.g. "Campus > Faculty".
-- Program Intake:           programme_batch_intake.name (there is no intake-capacity column).
-- No. of Students:          distinct student_profile rows with this programme + intake_id.
-- Programmes with no intake still appear once, with blank intake and 0 students.

SELECT
    CONCAT_WS(' > ', e4.name, e3.name, e2.name, e1.name)   AS `Faculty Name (Hierarchy)`,
    d.department_name                                      AS `Department Name`,
    p.programme_name                                       AS `Program Name`,
    p.programme_code                                       AS `Program Code`,
    p.year_of_start                                        AS `Program Starting Year`,
    pbi.name                                               AS `Program Intake`,
    pbi.batch_year                                         AS `Intake Batch Year`,
    COUNT(DISTINCT sp.ukid)                                AS `No. of Students Admitted/Mapped`
FROM programme p
JOIN department d                    ON d.department_id = p.department_id
-- department's institution entity hierarchy (faculty / school -> campus -> ...)
LEFT JOIN institution_entity e1      ON e1.id = d.parent_entity_id
LEFT JOIN institution_entity e2      ON e2.id = e1.parent_entity_id
LEFT JOIN institution_entity e3      ON e3.id = e2.parent_entity_id
LEFT JOIN institution_entity e4      ON e4.id = e3.parent_entity_id
LEFT JOIN programme_batch_intake pbi ON pbi.programme_id = p.programme_id
LEFT JOIN student_profile sp         ON sp.programme_id = p.programme_id
                                    AND sp.intake_id = pbi.id
WHERE p.is_deleted = 0
GROUP BY p.programme_id, pbi.id
ORDER BY `Faculty Name (Hierarchy)`, d.department_name, p.programme_name, pbi.batch_year;
