-- Institute Overview report (CHEDS/KHDA INSTITUTE - OVERVIEW sheet).
-- One row per institution (college) and academic year, columns in the order of the spec (seq 1 - 52).
-- Academic years = every year entered in regulatory_institutional_annual_statistics + the current academic year.
--   Year-specific columns (resignations, facilities ownership, ratio, drop-out rate) come from that year's statistics row;
--   the derived ratio / drop-out fallbacks reflect today's data and are used only on the current academic year row.
--   All other columns are institution-level (current values) and repeat on each year's row.
-- Sources: college (Institutional Settings), student_profile / user_attributes / authenticator (headcounts),
--   term + exam enrolment (drop-out rate), Infrastructure Management (infrastructure_master -> infrastructure_version /
--   infrastructure_type, hostel_allotment, asset_allotment), Transport Management (transport_allotment),
--   institution_entity + department (divisions), lesson (contact minutes).
-- Regulatory tables (Regulatory settings) take precedence over the derived values:
--   college_regulatory_details (institution code / type / gender, language, accommodations),
--   regulatory_accreditation (institution scope accreditations),
--   regulatory_institutional_annual_statistics (row of each academic year: resignations, facilities ownership,
--   student-faculty ratio, drop-out rate).
-- Infrastructure counts follow the spec's short-term solution: non archived infrastructure of the college, matched by
--   type name (Classroom, Laboratory, Library, Research Centre, Activity, Career, Sport / Gym / Swimming pool, Parking).
--   Types that are not set up yet (Research Centre, Career, Activity, Parking) report N / 0 until they are created.
-- Academic Year = academic year of the college's current term: latest regular (non-additional) term that has started
--   (all-programme term of the college, else a term of one of the college's programmes); falls back to the academic year
--   starting in September when the college has no term. Coded <start year><end year YY>, e.g. 2026-27 -> 202627.
-- Columns marked "Enhancement Required" have no source field yet (digii status "New DB Table Required") and are NULL.
-- Columns marked "To Be Checked" are derived values that need to be confirmed against the CHEDS definition / code list.
-- MySQL 5.x compatible: no CTEs / window functions.
SELECT
    COALESCE(NULLIF(TRIM(crd.regulator_institution_code), ''),
             c.university_code)                                         AS `Institution Code`,              -- regulator institution code, falls back to the university code
    c.college_name                                                      AS `Institution Name`,
    ay.acad_year_start * 100 + MOD(ay.acad_year_start + 1, 100)         AS `Academic Year`,
    COALESCE(NULLIF(TRIM(crd.regulator_institution_type_code), ''),
             c.financial_status)                                        AS `Institution Type`,              -- regulator institution type code; fallback To Be Checked: financial status, map to the CHEDS Institution Type list (e.g. PR)
    CASE WHEN UPPER(crd.student_gender) IN ('M', 'MALE')                THEN 'M'
         WHEN UPPER(crd.student_gender) IN ('F', 'FEMALE')              THEN 'F'
         WHEN UPPER(crd.student_gender) IN ('CE', 'CO_EDUCATION', 'CO-EDUCATION', 'COEDUCATION') THEN 'CE'
         WHEN UPPER(crd.student_gender) IN ('NCE', 'NON_CO_EDUCATION', 'NON-CO-EDUCATION', 'NON_COEDUCATION') THEN 'NCE'
         WHEN c.institution_type = 'CO_EDUCATION'                       THEN 'CE'
         WHEN c.institution_type IN ('MALE', 'BOYS', 'MEN')             THEN 'M'
         WHEN c.institution_type IN ('FEMALE', 'GIRLS', 'WOMEN')        THEN 'F'
         WHEN st.female_students > 0 AND st.male_students > 0           THEN 'CE'
         WHEN st.female_students > 0                                    THEN 'F'
         WHEN st.male_students > 0                                      THEN 'M' END AS `Institution Gender`, -- regulatory student gender, else Institutional Settings institution type, else active students' gender
    acc.bodies                                                          AS `Institutional Accreditation Body`, -- To Be Checked: institution scope accrediting body names, map to the CHEDS Accreditation Bodies code list
    acc.received_dates                                                  AS `Date international accreditation`, -- DD/MM/YYYY; ..., same order as the accreditation bodies
    acc.expiry_dates                                                    AS `International accreditation expiration`, -- DD/MM/YYYY; ..., same order as the accreditation bodies
    ras.faculty_resignations                                            AS `Faculty Resignations`,          -- regulatory annual statistics of the row's academic year
    ras.staff_resignations                                              AS `Staff Resignations`,            -- regulatory annual statistics of the row's academic year
    CASE WHEN UPPER(ras.facilities_ownership) IN ('O', 'OWNED')         THEN 'O'
         WHEN UPPER(ras.facilities_ownership) IN ('R', 'RENTED', 'LEASED') THEN 'R'
         WHEN UPPER(ras.facilities_ownership) IN ('U', 'UNKNOWN')       THEN 'U'
         ELSE ras.facilities_ownership END                              AS `Facilities Ownership`,          -- To Be Checked: regulatory annual statistics (free text), mapped to O / R / U where recognised
    NULL                                                                AS `Total area of Facilities`,      -- Enhancement Required (built area in sq. m on infrastructure)
    NULL                                                                AS `Total area of Classrooms`,      -- Enhancement Required
    NULL                                                                AS `Total area of Labs`,            -- Enhancement Required
    NULL                                                                AS `Total area of Libraries`,       -- Enhancement Required
    NULL                                                                AS `Total area of Residential area`, -- Enhancement Required
    NULL                                                                AS `Total area for Student Services`, -- Enhancement Required
    NULL                                                                AS `Total area for Administration`, -- Enhancement Required
    CONCAT(IF(ho.female_occupants > 0, 'Y', 'N'), 'F',
           IF(ho.male_occupants > 0, 'Y', 'N'), 'M')                    AS `Accommodations`,                -- To Be Checked: Y/N female + Y/N male confirmed hostel occupants (e.g. NFNM), map to the Accommodation facilities list
    IF(inf.activity_centres > 0, 'Y', 'N')                              AS `Student activities Centre`,     -- infra type like '%activit%'
    IF(inf.career_centres > 0, 'Y', 'N')                                AS `Careers Centre`,                -- infra type like '%career%'
    IF(inf.sports_facilities > 0, 'Y', 'N')                             AS `Sports Facilities`,             -- infra type Sports and Recreation / Gym / Swimming pool
    COALESCE(NULLIF(inf.parking_capacity, 0), inf.parking_areas, 0)     AS `Parking Spaces`,                -- capacity of parking infra, falls back to the number of parking infra
    NULL                                                                AS `Availability of facilities / services for People of Determination (Special Needs)`, -- Enhancement Required (Y / N)
    NULL                                                                AS `Types of facilities / services for People of Determination (Special needs)`,        -- Enhancement Required (special needs category codes, ';' separated)
    CONCAT(IF(tp.female_users > 0, 'Y', 'N'), 'F',
           IF(tp.male_users > 0, 'Y', 'N'), 'M')                        AS `Transportation`,                -- To Be Checked: Y/N female + Y/N male confirmed transport allotments (e.g. YFYM), map to the Transportation Type list
    crd.language_of_instruction                                         AS `Language of Instruction`,       -- regulatory details
    COALESCE(inf.classrooms, 0)                                         AS `Classrooms`,                    -- infra type = 'Classroom'
    COALESCE(inf.laboratories, 0)                                       AS `Laboratories`,                  -- infra type = 'Laboratory' / 'Lab'
    COALESCE(ras.student_faculty_ratio,
             IF(ay.is_current,
                ROUND(st.active_students / NULLIF(fc.active_faculty, 0), 2), NULL)) AS `Student - faculty ratio`, -- regulatory annual statistics; current year fallback To Be Checked: active students / active faculty headcount
    COALESCE(ras.student_dropout_rate,
             IF(ay.is_current,
                ROUND(100 * dr.leavers / NULLIF(dr.enrolled, 0), 2), NULL)) AS `Student-Drop out Rate`,   -- regulatory annual statistics; current year fallback To Be Checked: % of previous term's enrolled students who have since left
    inf.research_centres                                                AS `List of Research Centres`,      -- infra type like 'Research Cent%', comma separated
    dv.divisions                                                        AS `Names of top-level divisions/Names of administrative departments or units`, -- To Be Checked: Faculty-layer entities + non academic departments, ';' separated
    NULL                                                                AS `Library: Databases`,            -- Enhancement Required (Library Management)
    NULL                                                                AS `Library: Inter-Library Loan Indicator`, -- Enhancement Required (Y / N)
    NULL                                                                AS `Library: Books`,                -- Enhancement Required (Library holdings)
    COALESCE(lc.computers, 0)                                           AS `Library: Computers`,            -- To Be Checked: computer / laptop / desktop assets currently allotted to Library infrastructure
    inf.library_hours_per_week                                          AS `Library: Hours`,                -- To Be Checked: longest daily opening hours of Library infrastructure x 7 days (opening days are not captured)
    NULL                                                                AS `Library: Journals`,             -- Enhancement Required (Item Type = Journal)
    NULL                                                                AS `Library: Textbooks`,            -- Enhancement Required (Item Type = Textbook)
    NULL                                                                AS `Library: E-books`,              -- Enhancement Required (Item Type = E-Book)
    NULL                                                                AS `Library: E-media`,              -- Enhancement Required (Item Type = E-Media)
    NULL                                                                AS `Library E-serial`,              -- Enhancement Required (Item Type = E-Serials)
    cm.contact_minutes                                                  AS `Contact Minutes`,               -- To Be Checked: most common lesson (class) duration in minutes over the last 12 months
    CASE crd.environmental_accommodation WHEN 1 THEN 'Y' WHEN 0 THEN 'N' END AS `Environmental Accommodations`, -- regulatory details
    crd.environmental_accommodation_details                             AS `Details of Environmental Accommodations`,
    CASE crd.assessment_accommodation WHEN 1 THEN 'Y' WHEN 0 THEN 'N' END AS `Assessment Accommodations`, -- regulatory details
    crd.assessment_accommodation_details                                AS `Assessment Accommodations details`,
    CASE crd.instructional_accommodation WHEN 1 THEN 'Y' WHEN 0 THEN 'N' END AS `Instructional Accommodations`, -- regulatory details
    crd.instructional_accommodation_details                             AS `Instructional Accommodations details`,
    NULL                                                                AS `International Branch Campus Accreditation`, -- Enhancement Required (Y / N, international branch campuses only)
    DATE_FORMAT(CURDATE(), '%Y-%m-%d')                                  AS `Last Updated`                   -- report date
FROM college c
JOIN (
    -- report academic years of each college: every academic year entered in the regulatory annual statistics,
    -- plus the current academic year (added only when it has no statistics row yet)
    SELECT cy.college_id,
           COALESCE(yrs.acad_year_start, cy.acad_year_start)                       AS acad_year_start,
           COALESCE(yrs.acad_year_start, cy.acad_year_start) = cy.acad_year_start  AS is_current
    FROM (
        -- current academic year (start year): academic year of the college's current term
        SELECT c2.college_id,
               COALESCE(
                   (SELECT t.acad_year_start
                    FROM term t
                    WHERE ((t.all_programmes = 1 AND t.college_id = c2.college_id)
                           OR t.programme_id IN (SELECT pr.programme_id FROM programme pr WHERE pr.college_id = c2.college_id))
                      AND IFNULL(t.additional_term, 0) = 0
                      AND t.starts <= CURDATE()
                    ORDER BY t.starts DESC, t.id DESC
                    LIMIT 1),
                   YEAR(CURDATE()) - (MONTH(CURDATE()) < 9)) AS acad_year_start -- no term set up: academic year starting in September
        FROM college c2
    ) cy
    JOIN (
        SELECT r.college_id, r.acad_year_start FROM regulatory_institutional_annual_statistics r
        UNION ALL
        SELECT c3.college_id, NULL FROM college c3                                -- placeholder for the current academic year
    ) yrs ON yrs.college_id = cy.college_id
    WHERE yrs.acad_year_start IS NOT NULL
       OR NOT EXISTS (SELECT 1
                      FROM regulatory_institutional_annual_statistics r2
                      WHERE r2.college_id = cy.college_id AND r2.acad_year_start = cy.acad_year_start)
) ay ON ay.college_id = c.college_id
LEFT JOIN college_regulatory_details crd ON crd.college_id = c.college_id
LEFT JOIN regulatory_institutional_annual_statistics ras                    -- unique per college + academic year
       ON ras.college_id = c.college_id AND ras.acad_year_start = ay.acad_year_start
LEFT JOIN (
    -- institution scope accreditations; bodies and dates in the same order (missing dates left empty to keep positions)
    SELECT ra.college_id,
           GROUP_CONCAT(TRIM(ra.accrediting_body)
                        ORDER BY ra.received_on IS NULL, ra.received_on, ra.id SEPARATOR '; ')  AS bodies,
           GROUP_CONCAT(IFNULL(DATE_FORMAT(ra.received_on, '%d/%m/%Y'), '')
                        ORDER BY ra.received_on IS NULL, ra.received_on, ra.id SEPARATOR '; ')  AS received_dates,
           GROUP_CONCAT(IFNULL(DATE_FORMAT(ra.valid_until, '%d/%m/%Y'), '')
                        ORDER BY ra.received_on IS NULL, ra.received_on, ra.id SEPARATOR '; ')  AS expiry_dates
    FROM regulatory_accreditation ra
    WHERE ra.scope = 'INSTITUTION'
      AND ra.accreditation_type IN ('NATIONAL_ACCREDITATION', 'INTERNATIONAL_ACCREDITATION')
    GROUP BY ra.college_id
) acc ON acc.college_id = c.college_id
LEFT JOIN (
    -- active students (no custom student status, not alumni, active login) by gender
    SELECT COALESCE(sp.college_id, ua.college_id)       AS college_id,
           COUNT(*)                                     AS active_students,
           SUM(LOWER(sp.gender) = 'female')             AS female_students,
           SUM(LOWER(sp.gender) = 'male')               AS male_students
    FROM student_profile sp
    JOIN user_attributes ua ON ua.ukid = sp.ukid
    JOIN authenticator a    ON a.ukid = sp.ukid AND a.is_active = 1
    WHERE sp.student_status_id IS NULL
      AND NOT EXISTS (SELECT 1 FROM alumni_profile ap WHERE ap.ukid = sp.ukid)
    GROUP BY COALESCE(sp.college_id, ua.college_id)
) st ON st.college_id = c.college_id
LEFT JOIN (
    -- active faculty headcount
    SELECT ua.college_id, COUNT(*) AS active_faculty
    FROM user_attributes ua
    JOIN authenticator a ON a.ukid = ua.ukid AND a.is_active = 1
    WHERE ua.user_type = 'faculty'
    GROUP BY ua.college_id
) fc ON fc.college_id = c.college_id
LEFT JOIN (
    -- students enrolled in courses in the previous regular term and how many of them have left since
    SELECT x.college_id, COUNT(*) AS enrolled, SUM(x.has_left) AS leavers
    FROM (
        SELECT DISTINCT
               COALESCE(sp.college_id, ua.college_id)   AS college_id,
               spe.ukid,
               (sp.student_status_id IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM alumni_profile ap WHERE ap.ukid = sp.ukid)) AS has_left
        FROM ems_student_programme_enrollment spe
        JOIN ems_examination ee  ON ee.id = spe.exam_id
        JOIN term t              ON t.id = ee.term_id AND IFNULL(t.additional_term, 0) = 0
        JOIN (
            -- latest regular term that has ended and has exam enrolments
            SELECT MAX(t2.acad_year_start * 100 + t2.sequence * 10) AS period_code
            FROM term t2
            WHERE DATE(t2.ends) < CURDATE() AND IFNULL(t2.additional_term, 0) = 0
              AND EXISTS (SELECT 1
                          FROM ems_examination ee2
                          JOIN ems_student_programme_enrollment spe2 ON spe2.exam_id = ee2.id
                          WHERE ee2.term_id = t2.id)
        ) prev ON prev.period_code = t.acad_year_start * 100 + t.sequence * 10
        JOIN student_profile sp  ON sp.ukid = spe.ukid
        JOIN user_attributes ua  ON ua.ukid = spe.ukid
        WHERE EXISTS (SELECT 1
                      FROM ems_student_course_enrollment sce
                      WHERE sce.student_programme_enrollment_id = spe.id
                        AND sce.enrollment_status IN ('ENROLLED', 'AUTO_ENROLLED'))
    ) x
    GROUP BY x.college_id
) dr ON dr.college_id = c.college_id
LEFT JOIN (
    -- non archived infrastructure of the college by type name
    SELECT
        iv.college_id,
        SUM(LOWER(it.type) = 'classroom')                                              AS classrooms,
        SUM(LOWER(it.type) IN ('laboratory', 'lab'))                                    AS laboratories,
        SUM(LOWER(it.type) LIKE '%activit%')                                            AS activity_centres,
        SUM(LOWER(it.type) LIKE '%career%')                                             AS career_centres,
        SUM(LOWER(it.type) LIKE '%sport%' OR LOWER(it.type) LIKE '%gym%'
            OR LOWER(it.type) LIKE '%swimming%')                                        AS sports_facilities,
        SUM(LOWER(it.type) LIKE '%parking%')                                            AS parking_areas,
        SUM(CASE WHEN LOWER(it.type) LIKE '%parking%' THEN iv.capacity END)             AS parking_capacity,
        GROUP_CONCAT(DISTINCT CASE WHEN LOWER(it.type) LIKE 'research cent%' THEN iv.name END
                     ORDER BY iv.name SEPARATOR ', ')                                   AS research_centres,
        ROUND(7 * MAX(CASE WHEN LOWER(it.type) = 'library'
                           THEN TIME_TO_SEC(TIMEDIFF(iv.closing_time, iv.opening_time)) / 3600 END)) AS library_hours_per_week
    FROM infrastructure_master im
    JOIN infrastructure_version iv ON iv.id = im.infrastructure_version_id
    JOIN infrastructure_type it    ON it.id = im.type_id
    WHERE im.archived = 0
    GROUP BY iv.college_id
) inf ON inf.college_id = c.college_id
LEFT JOIN (
    -- computer assets currently allotted to library infrastructure
    SELECT iv.college_id, COUNT(DISTINCT aa.asset_id) AS computers
    FROM asset_allotment aa
    JOIN infrastructure_version iv ON iv.id = aa.infrastructure_id
    JOIN infrastructure_type it    ON it.id = iv.type_id AND LOWER(it.type) = 'library'
    JOIN asset a                   ON a.id = aa.asset_id AND a.is_deleted = 0
    JOIN asset_product ap          ON ap.id = a.product_id
    JOIN asset_category ac         ON ac.id = ap.category_id
    WHERE aa.status = 'confirmed' AND aa.alloted_status = 'ALLOTED'
      AND (LOWER(ac.name) LIKE '%comput%' OR LOWER(ac.name) LIKE '%laptop%' OR LOWER(ac.name) LIKE '%desktop%'
           OR LOWER(ap.name) LIKE '%comput%' OR LOWER(ap.name) LIKE '%laptop%' OR LOWER(ap.name) LIKE '%desktop%')
    GROUP BY iv.college_id
) lc ON lc.college_id = c.college_id
CROSS JOIN (
    -- current (confirmed) hostel occupants by gender
    SELECT SUM(LOWER(sp.gender) = 'female') AS female_occupants,
           SUM(LOWER(sp.gender) = 'male')   AS male_occupants
    FROM hostel_allotment ha
    JOIN student_profile sp ON sp.ukid = ha.occupant_ukid
    WHERE ha.status = 'confirmed'
) ho
CROSS JOIN (
    -- confirmed transport allotments of active users by gender
    SELECT SUM(LOWER(COALESCE(sp.gender, fp.gender, ap.gender)) = 'female') AS female_users,
           SUM(LOWER(COALESCE(sp.gender, fp.gender, ap.gender)) = 'male')   AS male_users
    FROM transport_allotment ta
    JOIN authenticator a         ON a.ukid = ta.ukid AND a.is_active = 1
    LEFT JOIN student_profile sp ON sp.ukid = ta.ukid
    LEFT JOIN faculty_profile fp ON fp.ukid = ta.ukid
    LEFT JOIN admin_profile ap   ON ap.ukid = ta.ukid
    WHERE ta.status = 'CONFIRMED'
) tp
CROSS JOIN (
    -- top-level academic divisions (Faculty layer) followed by the administrative (non academic) departments
    SELECT GROUP_CONCAT(u.name ORDER BY u.grp, u.name SEPARATOR '; ') AS divisions
    FROM (
        SELECT 1 AS grp, TRIM(ie.name) AS name
        FROM institution_entity ie
        JOIN institution_layer il ON il.id = ie.layer_id AND il.name = 'Faculty'
        UNION
        SELECT 2, TRIM(d.department_name)
        FROM department d
        WHERE d.category = 'non academic'
    ) u
) dv
CROSS JOIN (
    -- most common lesson duration over the last 12 months
    SELECT MAX(d.mins) AS contact_minutes
    FROM (
        SELECT TIMESTAMPDIFF(MINUTE, l.start, l.end) AS mins
        FROM lesson l
        WHERE l.start >= CURDATE() - INTERVAL 12 MONTH
          AND l.end > l.start
        GROUP BY TIMESTAMPDIFF(MINUTE, l.start, l.end)
        ORDER BY COUNT(*) DESC
        LIMIT 1
    ) d
) cm
ORDER BY `Institution Name`, `Academic Year`;
