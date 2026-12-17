-- Module: Analytics Dashboard — Monthly Active Users by User Type
-- One row per month with the number of distinct users who logged in at least
-- once in that month, split into one column per user type, for every month
-- with login data.
--
-- Schema:
--   login_details   (ld) -> ukid, timestamp (login time), success
--   user_attributes (ua) -> ukid, user_type ('student' / 'faculty' /
--                           'administrator' / 'prospective_student' / ...)
--
-- Notes:
--   Active user = a user with at least one successful login (ld.success = 1)
--   in the month.
--   other_users = any user_type not listed as its own column, plus logins whose
--   ukid has no user_attributes row or a NULL user_type. To give a type its own
--   column, list the user types present with
--     SELECT DISTINCT user_type FROM user_attributes;
--   then add a COUNT(DISTINCT CASE ...) line for it and add it to the
--   NOT IN list of other_users.
--   total_active_users = all distinct active users in the month (equals the sum
--   of the other columns, since each user has one user_type).
--   Covers all months present in login_details, including the current
--   (partial) month.
--   Months are taken from ld.timestamp in the database's stored timezone.

SELECT
    DATE_FORMAT(ld.timestamp, '%b %Y')                                              AS `month`,
    COUNT(DISTINCT CASE WHEN ua.user_type = 'student'             THEN ld.ukid END) AS student_users,
    COUNT(DISTINCT CASE WHEN ua.user_type = 'faculty'             THEN ld.ukid END) AS faculty_users,
    COUNT(DISTINCT CASE WHEN ua.user_type = 'administrator'       THEN ld.ukid END) AS administrator_users,
    COUNT(DISTINCT CASE WHEN ua.user_type = 'prospective_student' THEN ld.ukid END) AS prospective_student_users,
    COUNT(DISTINCT CASE WHEN ua.user_type IS NULL
                          OR ua.user_type NOT IN ('student', 'faculty', 'administrator', 'prospective_student')
                        THEN ld.ukid END)                                           AS other_users,
    COUNT(DISTINCT ld.ukid)                                                         AS total_active_users
FROM login_details ld
LEFT JOIN user_attributes ua ON ua.ukid = ld.ukid
WHERE ld.success = 1
GROUP BY DATE_FORMAT(ld.timestamp, '%Y-%m'), DATE_FORMAT(ld.timestamp, '%b %Y')
ORDER BY DATE_FORMAT(ld.timestamp, '%Y-%m');
