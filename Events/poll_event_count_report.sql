-- Poll & Event Count — last 1 year
-- Total number of polls (booths) and events in the last 1 year.
--   Polls  = booth rows, dated by created_timestamp.
--   Events = event_information rows, dated by start_datetime.

SELECT
    (SELECT COUNT(*) FROM booth
      WHERE created_timestamp >= DATE_SUB(NOW(), INTERVAL 1 YEAR))  AS `Polls`,
    (SELECT COUNT(*) FROM event_information
      WHERE start_datetime >= DATE_SUB(NOW(), INTERVAL 1 YEAR)
        AND start_datetime <= NOW())                                AS `Events`;
