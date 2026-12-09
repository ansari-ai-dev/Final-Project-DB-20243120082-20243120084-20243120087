-- ============================================================================
-- 12_data_checks.sql  -  row counts and business-rule audit of the loaded data
-- Phase 3. Owner: Esa. Run in MySQL Workbench after the data is loaded; screenshot both results.
--
-- Result 1: row count of every table.
-- Result 2: one line per business rule. "violations" must be 0 on every line.
--           Rules enforced directly by constraints (BR-01, 02, 13, 15, 16, 17, 19) are tested
--           by scripts/test_constraints.py instead.
-- Result 3 (after the marker below): table and index sizes, MySQL only.
-- ============================================================================
USE smart_campus;

-- ---- Result 1: row counts ----------------------------------------------------
SELECT 'department' AS table_name, COUNT(*) AS row_count FROM department
UNION ALL SELECT 'teacher',             COUNT(*) FROM teacher
UNION ALL SELECT 'student',             COUNT(*) FROM student
UNION ALL SELECT 'course',              COUNT(*) FROM course
UNION ALL SELECT 'course_prerequisite', COUNT(*) FROM course_prerequisite
UNION ALL SELECT 'semester',            COUNT(*) FROM semester
UNION ALL SELECT 'classroom',           COUNT(*) FROM classroom
UNION ALL SELECT 'section',             COUNT(*) FROM section
UNION ALL SELECT 'section_meeting',     COUNT(*) FROM section_meeting
UNION ALL SELECT 'enrollment',          COUNT(*) FROM enrollment
UNION ALL SELECT 'class_session',       COUNT(*) FROM class_session
UNION ALL SELECT 'attendance',          COUNT(*) FROM attendance
UNION ALL SELECT 'invoice',             COUNT(*) FROM invoice
UNION ALL SELECT 'payment',             COUNT(*) FROM payment
UNION ALL SELECT 'user_account',        COUNT(*) FROM user_account
UNION ALL SELECT 'grade_audit',         COUNT(*) FROM grade_audit;

-- ---- Result 2: business-rule audit (every line must show 0) -------------------
SELECT 'BR-03 active seats above section capacity' AS check_name, COUNT(*) AS violations FROM (
  SELECT s.section_id
  FROM section s JOIN enrollment e ON e.section_id = s.section_id AND e.status = 'active'
  GROUP BY s.section_id, s.capacity
  HAVING COUNT(*) > s.capacity) x
UNION ALL
SELECT 'BR-04 section capacity above room capacity', COUNT(*) FROM (
  SELECT DISTINCT s.section_id
  FROM section s
  JOIN section_meeting m ON m.section_id = s.section_id
  JOIN classroom r ON r.classroom_id = m.classroom_id
  WHERE s.capacity > r.capacity) x
UNION ALL
SELECT 'BR-05 prerequisite not passed before registration', COUNT(*) FROM (
  SELECT e.enrollment_id
  FROM enrollment e
  JOIN section sec ON sec.section_id = e.section_id
  JOIN semester sem ON sem.semester_id = sec.semester_id
  JOIN course_prerequisite p ON p.course_id = sec.course_id
  WHERE NOT EXISTS (
    SELECT 1
    FROM enrollment e2
    JOIN section s2 ON s2.section_id = e2.section_id
    JOIN semester sem2 ON sem2.semester_id = s2.semester_id
    WHERE e2.student_id = e.student_id
      AND s2.course_id = p.required_course_id
      AND e2.final_score >= 60
      AND sem2.end_date < sem.reg_start)) x
UNION ALL
SELECT 'BR-06 student time clash in one semester', COUNT(*) FROM (
  SELECT e1.enrollment_id
  FROM enrollment e1
  JOIN section s1 ON s1.section_id = e1.section_id
  JOIN section_meeting m1 ON m1.section_id = s1.section_id
  JOIN enrollment e2 ON e2.student_id = e1.student_id AND e2.enrollment_id < e1.enrollment_id
  JOIN section s2 ON s2.section_id = e2.section_id AND s2.semester_id = s1.semester_id
  JOIN section_meeting m2 ON m2.section_id = s2.section_id
  WHERE e1.status = 'active' AND e2.status = 'active'
    AND m1.weekday = m2.weekday
    AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period) x
UNION ALL
SELECT 'BR-07 same course twice in one semester', COUNT(*) FROM (
  SELECT e.student_id, s.semester_id, s.course_id
  FROM enrollment e JOIN section s ON s.section_id = e.section_id
  WHERE e.status = 'active'
  GROUP BY e.student_id, s.semester_id, s.course_id
  HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'BR-08 room used twice at overlapping times', COUNT(*) FROM (
  SELECT m1.meeting_id
  FROM section_meeting m1
  JOIN section s1 ON s1.section_id = m1.section_id
  JOIN section_meeting m2 ON m2.classroom_id = m1.classroom_id AND m2.meeting_id < m1.meeting_id
  JOIN section s2 ON s2.section_id = m2.section_id AND s2.semester_id = s1.semester_id
  WHERE m1.weekday = m2.weekday
    AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period) x
UNION ALL
SELECT 'BR-09 teacher in two places at overlapping times', COUNT(*) FROM (
  SELECT m1.meeting_id
  FROM section_meeting m1
  JOIN section s1 ON s1.section_id = m1.section_id
  JOIN section s2 ON s2.teacher_id = s1.teacher_id AND s2.semester_id = s1.semester_id
                 AND s2.section_id <> s1.section_id
  JOIN section_meeting m2 ON m2.section_id = s2.section_id
  WHERE m1.weekday = m2.weekday
    AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period) x
UNION ALL
SELECT 'BR-10 more than 25 active credits in a semester', COUNT(*) FROM (
  SELECT e.student_id, s.semester_id
  FROM enrollment e
  JOIN section s ON s.section_id = e.section_id
  JOIN course c ON c.course_id = s.course_id
  WHERE e.status = 'active'
  GROUP BY e.student_id, s.semester_id
  HAVING SUM(c.credits) > 25) x
UNION ALL
SELECT 'BR-11 enrolled while an invoice was overdue and unpaid', COUNT(*) FROM (
  SELECT e.enrollment_id
  FROM enrollment e
  JOIN invoice i ON i.student_id = e.student_id AND i.due_date < e.enrolled_on
  WHERE i.amount > COALESCE((SELECT SUM(p.amount) FROM payment p
                             WHERE p.invoice_id = i.invoice_id AND DATE(p.paid_at) <= e.enrolled_on), 0)) x
UNION ALL
SELECT 'BR-12 enrollment outside the registration period', COUNT(*) FROM (
  SELECT e.enrollment_id
  FROM enrollment e
  JOIN section s ON s.section_id = e.section_id
  JOIN semester sem ON sem.semester_id = s.semester_id
  WHERE e.enrolled_on < sem.reg_start OR e.enrolled_on > sem.reg_end) x
UNION ALL
SELECT 'BR-18 payments above invoice amount', COUNT(*) FROM (
  SELECT i.invoice_id
  FROM invoice i JOIN payment p ON p.invoice_id = i.invoice_id
  GROUP BY i.invoice_id, i.amount
  HAVING SUM(p.amount) > i.amount) x
UNION ALL
SELECT 'enrolled before the student joined', COUNT(*) FROM (
  SELECT e.enrollment_id
  FROM enrollment e JOIN student st ON st.student_id = e.student_id
  WHERE e.enrolled_on < st.enrolled_on) x
UNION ALL
SELECT 'teaching section with an inactive teacher', COUNT(*) FROM (
  SELECT s.section_id
  FROM section s JOIN teacher t ON t.teacher_id = s.teacher_id
  WHERE t.status <> 'active') x;

-- ---- MYSQL-ONLY (run separately; not used by the SQLite test) -------------------
-- Result 3: table and index sizes, in kilobytes. Copy the screenshot into docs/03_physical_design.md.
SELECT table_name,
       table_rows                          AS approx_rows,
       ROUND(data_length  / 1024)          AS data_kb,
       ROUND(index_length / 1024)          AS index_kb,
       ROUND((data_length + index_length) / 1024) AS total_kb
FROM information_schema.tables
WHERE table_schema = 'smart_campus'
ORDER BY (data_length + index_length) DESC;
