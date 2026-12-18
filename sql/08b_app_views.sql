-- View and grant for the demo app (Phase 6B). Owner: Ali.
-- Run after 08_security.sql, as root:  source sql/08b_app_views.sql;
USE smart_campus;

-- Sections of the latest semester with their seat limit, so the app can show
-- seats taken, seats left and whether registration is open (BR-03, BR-12).
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_open_sections AS
SELECT sec.section_id, c.course_code, c.title, c.credits, sec.section_no,
       t.name AS teacher_name, sem.name AS semester, sem.reg_start, sem.reg_end,
       (CURDATE() BETWEEN sem.reg_start AND sem.reg_end) AS registration_open,
       sec.capacity,
       COALESCE(e.taken, 0) AS seats_taken,
       sec.capacity - COALESCE(e.taken, 0) AS seats_left
FROM section sec
JOIN course c ON c.course_id = sec.course_id
JOIN teacher t ON t.teacher_id = sec.teacher_id
JOIN semester sem ON sem.semester_id = sec.semester_id
LEFT JOIN (SELECT section_id, COUNT(*) AS taken
           FROM enrollment WHERE status = 'active' GROUP BY section_id) e
       ON e.section_id = sec.section_id
WHERE sem.semester_id = (SELECT semester_id FROM semester ORDER BY start_date DESC LIMIT 1);

GRANT SELECT ON smart_campus.v_open_sections TO 'role_student';
