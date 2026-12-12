-- Roles, privileges, views
-- Phase 6A. Owner: Ali
-- Run as root, after 01_schema.sql and 02_data.sql, with the mysql client or Workbench.
-- The database name below must match 01_schema.sql.
-- Test passwords are placeholders for a local test server only. Never use real passwords here.

USE smart_campus;

-- ============================================================
-- 1. Roles (least privilege, from section 5 and 11.2 of 01_requirements.md)
-- ============================================================
CREATE ROLE IF NOT EXISTS 'role_admin', 'role_registrar', 'role_teacher', 'role_student', 'role_finance';

-- ============================================================
-- 2. Test users, one per role
-- ============================================================
CREATE USER IF NOT EXISTS 'admin_test'@'localhost'     IDENTIFIED BY 'Test#Admin1';
CREATE USER IF NOT EXISTS 'registrar_test'@'localhost' IDENTIFIED BY 'Test#Registrar1';
CREATE USER IF NOT EXISTS 'teacher_test'@'localhost'   IDENTIFIED BY 'Test#Teacher1';
CREATE USER IF NOT EXISTS 'student_test'@'localhost'   IDENTIFIED BY 'Test#Student1';
CREATE USER IF NOT EXISTS 'finance_test'@'localhost'   IDENTIFIED BY 'Test#Finance1';

GRANT 'role_admin'     TO 'admin_test'@'localhost';
GRANT 'role_registrar' TO 'registrar_test'@'localhost';
GRANT 'role_teacher'   TO 'teacher_test'@'localhost';
GRANT 'role_student'   TO 'student_test'@'localhost';
GRANT 'role_finance'   TO 'finance_test'@'localhost';

SET DEFAULT ROLE 'role_admin'     TO 'admin_test'@'localhost';
SET DEFAULT ROLE 'role_registrar' TO 'registrar_test'@'localhost';
SET DEFAULT ROLE 'role_teacher'   TO 'teacher_test'@'localhost';
SET DEFAULT ROLE 'role_student'   TO 'student_test'@'localhost';
SET DEFAULT ROLE 'role_finance'   TO 'finance_test'@'localhost';

-- Link the test users to application accounts (login_name = MySQL user name).
-- student_id and teacher_id are unique in user_account, so the script picks a student with an
-- active enrollment and a teacher with sections who do not have an account yet.
-- The hash is a dummy value, not a real password.
INSERT IGNORE INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) VALUES
  ('admin_test',     'not-a-real-hash', 'administrator', 'active', NULL, NULL),
  ('registrar_test', 'not-a-real-hash', 'registrar',     'active', NULL, NULL),
  ('finance_test',   'not-a-real-hash', 'finance',       'active', NULL, NULL);

INSERT IGNORE INTO user_account (login_name, password_hash, role, status, student_id, teacher_id)
SELECT 'student_test', 'not-a-real-hash', 'student', 'active', s.student_id, NULL
FROM student s
WHERE EXISTS (SELECT 1 FROM enrollment e WHERE e.student_id = s.student_id AND e.status = 'active')
  AND NOT EXISTS (SELECT 1 FROM user_account ua WHERE ua.student_id = s.student_id)
ORDER BY s.student_id
LIMIT 1;

INSERT IGNORE INTO user_account (login_name, password_hash, role, status, student_id, teacher_id)
SELECT 'teacher_test', 'not-a-real-hash', 'teacher', 'active', NULL, t.teacher_id
FROM teacher t
WHERE EXISTS (SELECT 1 FROM section sec WHERE sec.teacher_id = t.teacher_id)
  AND NOT EXISTS (SELECT 1 FROM user_account ua WHERE ua.teacher_id = t.teacher_id)
ORDER BY t.teacher_id
LIMIT 1;

-- If every student and teacher already has an account (the generated data does), the inserts above
-- add nothing. Then one existing account of each kind is renamed to the test login name, on the
-- local database only. UPDATE IGNORE leaves the row alone if the name already exists, so the
-- script can be run again.
UPDATE IGNORE user_account
SET login_name = 'student_test'
WHERE account_id = (
  SELECT account_id FROM (
    SELECT ua.account_id
    FROM user_account ua
    JOIN enrollment e ON e.student_id = ua.student_id AND e.status = 'active'
    WHERE ua.role = 'student' AND ua.status = 'active'
    ORDER BY ua.account_id
    LIMIT 1
  ) pick
);

UPDATE IGNORE user_account
SET login_name = 'teacher_test'
WHERE account_id = (
  SELECT account_id FROM (
    SELECT ua.account_id
    FROM user_account ua
    JOIN section sec ON sec.teacher_id = ua.teacher_id
    WHERE ua.role = 'teacher' AND ua.status = 'active'
    ORDER BY ua.account_id
    LIMIT 1
  ) pick
);
-- Check: this must list five rows (admin, registrar, finance, student, teacher).
SELECT login_name, role, student_id, teacher_id FROM user_account WHERE login_name LIKE '%\_test';

-- ============================================================
-- 3. Views (SQL SECURITY DEFINER: the view reads the tables, the user only needs the view)
--    The current user is found with USER(), which is the connected user.
-- ============================================================
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_me AS
SELECT account_id, role, student_id, teacher_id
FROM user_account
WHERE login_name = SUBSTRING_INDEX(USER(), '@', 1)
  AND status = 'active';

-- Student views: own data only
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_my_profile AS
SELECT s.student_no, s.name, s.gender, s.email, s.enrolled_on, s.status,
       d.code AS department_code, d.name AS department_name
FROM v_me me
JOIN student s ON s.student_id = me.student_id
JOIN department d ON d.department_id = s.department_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_my_timetable AS
SELECT sem.name AS semester, c.course_code, c.title, sec.section_no,
       m.weekday, m.start_period, m.end_period, r.building, r.room_no
FROM v_me me
JOIN enrollment e ON e.student_id = me.student_id AND e.status = 'active'
JOIN section sec ON sec.section_id = e.section_id
JOIN course c ON c.course_id = sec.course_id
JOIN semester sem ON sem.semester_id = sec.semester_id
JOIN section_meeting m ON m.section_id = sec.section_id
JOIN classroom r ON r.classroom_id = m.classroom_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_my_grades AS
SELECT sem.name AS semester, c.course_code, c.title, c.credits, e.status, e.final_score,
       CASE WHEN e.final_score IS NULL THEN NULL
            WHEN e.final_score >= 60 THEN 'pass' ELSE 'fail' END AS result
FROM v_me me
JOIN enrollment e ON e.student_id = me.student_id
JOIN section sec ON sec.section_id = e.section_id
JOIN course c ON c.course_id = sec.course_id
JOIN semester sem ON sem.semester_id = sec.semester_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_my_attendance AS
SELECT sem.name AS semester, c.course_code, cs.session_date, a.mark
FROM v_me me
JOIN enrollment e ON e.student_id = me.student_id
JOIN attendance a ON a.enrollment_id = e.enrollment_id
JOIN class_session cs ON cs.session_id = a.session_id
JOIN section sec ON sec.section_id = e.section_id
JOIN course c ON c.course_id = sec.course_id
JOIN semester sem ON sem.semester_id = sec.semester_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_my_invoices AS
SELECT i.invoice_id, sem.name AS semester, i.amount,
       COALESCE(p.paid, 0) AS paid,
       i.amount - COALESCE(p.paid, 0) AS balance,
       i.issue_date, i.due_date
FROM v_me me
JOIN invoice i ON i.student_id = me.student_id
JOIN semester sem ON sem.semester_id = i.semester_id
LEFT JOIN (SELECT invoice_id, SUM(amount) AS paid FROM payment GROUP BY invoice_id) p
       ON p.invoice_id = i.invoice_id;

-- Teacher views: own sections only
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_teacher_timetable AS
SELECT sem.name AS semester, c.course_code, c.title, sec.section_id, sec.section_no,
       m.weekday, m.start_period, m.end_period, r.building, r.room_no
FROM v_me me
JOIN section sec ON sec.teacher_id = me.teacher_id
JOIN course c ON c.course_id = sec.course_id
JOIN semester sem ON sem.semester_id = sec.semester_id
JOIN section_meeting m ON m.section_id = sec.section_id
JOIN classroom r ON r.classroom_id = m.classroom_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_teacher_students AS
SELECT e.enrollment_id, sec.section_id, c.course_code, s.student_no, s.name, e.final_score
FROM v_me me
JOIN section sec ON sec.teacher_id = me.teacher_id
JOIN course c ON c.course_id = sec.course_id
JOIN enrollment e ON e.section_id = sec.section_id AND e.status = 'active'
JOIN student s ON s.student_id = e.student_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_teacher_sessions AS
SELECT cs.session_id, sec.section_id, c.course_code, cs.session_date, cs.topic
FROM v_me me
JOIN section sec ON sec.teacher_id = me.teacher_id
JOIN course c ON c.course_id = sec.course_id
JOIN class_session cs ON cs.section_id = sec.section_id;

-- Finance views: limited student data and balances
CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_finance_students AS
SELECT s.student_id, s.student_no, s.name, d.code AS department_code
FROM student s
JOIN department d ON d.department_id = s.department_id;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_invoice_balance AS
SELECT i.invoice_id, s.student_no, s.name, sem.name AS semester, i.amount,
       COALESCE(p.paid, 0) AS paid,
       i.amount - COALESCE(p.paid, 0) AS balance,
       i.due_date
FROM invoice i
JOIN student s ON s.student_id = i.student_id
JOIN semester sem ON sem.semester_id = i.semester_id
LEFT JOIN (SELECT invoice_id, SUM(amount) AS paid FROM payment GROUP BY invoice_id) p
       ON p.invoice_id = i.invoice_id;

-- ============================================================
-- 4. Procedures for teacher writes (the teacher may change only own sections, BR-20)
--    Run this block with the mysql client or Workbench, because it uses DELIMITER.
-- ============================================================
DROP PROCEDURE IF EXISTS sp_teacher_set_score;
DROP PROCEDURE IF EXISTS sp_teacher_mark_attendance;

DELIMITER $$

CREATE PROCEDURE sp_teacher_set_score(IN p_enrollment_id INT, IN p_score DECIMAL(5,2))
SQL SECURITY DEFINER
BEGIN
  DECLARE v_ok INT DEFAULT 0;
  SELECT COUNT(*) INTO v_ok
  FROM enrollment e
  JOIN section sec ON sec.section_id = e.section_id
  JOIN v_me me ON me.teacher_id = sec.teacher_id
  WHERE e.enrollment_id = p_enrollment_id AND e.status = 'active';
  IF v_ok = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Not allowed: this enrollment is not in one of your sections';
  END IF;
  UPDATE enrollment SET final_score = p_score WHERE enrollment_id = p_enrollment_id;
END$$

CREATE PROCEDURE sp_teacher_mark_attendance(IN p_enrollment_id INT, IN p_session_id INT, IN p_mark VARCHAR(10))
SQL SECURITY DEFINER
BEGIN
  DECLARE v_section INT DEFAULT NULL;
  SELECT e.section_id INTO v_section
  FROM enrollment e
  JOIN class_session cs ON cs.section_id = e.section_id AND cs.session_id = p_session_id
  JOIN section sec ON sec.section_id = e.section_id
  JOIN v_me me ON me.teacher_id = sec.teacher_id
  WHERE e.enrollment_id = p_enrollment_id AND e.status = 'active'
  LIMIT 1;
  IF v_section IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Not allowed: enrollment and session are not in one of your sections';
  END IF;
  INSERT INTO attendance (enrollment_id, session_id, section_id, mark)
  VALUES (p_enrollment_id, p_session_id, v_section, p_mark)
  ON DUPLICATE KEY UPDATE mark = p_mark;
END$$

DROP PROCEDURE IF EXISTS sp_my_enroll$$

CREATE PROCEDURE sp_my_enroll(IN p_section_id INT, OUT p_status VARCHAR(10), OUT p_message VARCHAR(200))
SQL SECURITY DEFINER
BEGIN
  DECLARE v_student INT DEFAULT NULL;
  SELECT student_id INTO v_student FROM v_me WHERE role = 'student' LIMIT 1;
  IF v_student IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Not allowed: only a student account can enroll';
  END IF;
  CALL sp_enroll_student(v_student, p_section_id, p_status, p_message);
END$$

DELIMITER ;

-- ============================================================
-- 5. Privileges
--    Nobody gets DELETE on records with history (BR-19): records are deactivated.
-- ============================================================

-- Administrator: read all, change accounts and departments
GRANT SELECT ON smart_campus.* TO 'role_admin';
GRANT INSERT, UPDATE ON smart_campus.user_account TO 'role_admin';
GRANT INSERT, UPDATE ON smart_campus.department   TO 'role_admin';

-- Registrar: academic records. Attendance and grades are read-only (final_score is not updatable).
GRANT SELECT ON smart_campus.department          TO 'role_registrar';
GRANT SELECT ON smart_campus.student             TO 'role_registrar';
GRANT SELECT ON smart_campus.teacher             TO 'role_registrar';
GRANT SELECT ON smart_campus.course              TO 'role_registrar';
GRANT SELECT ON smart_campus.course_prerequisite TO 'role_registrar';
GRANT SELECT ON smart_campus.semester            TO 'role_registrar';
GRANT SELECT ON smart_campus.classroom           TO 'role_registrar';
GRANT SELECT ON smart_campus.section             TO 'role_registrar';
GRANT SELECT ON smart_campus.section_meeting     TO 'role_registrar';
GRANT SELECT ON smart_campus.class_session       TO 'role_registrar';
GRANT SELECT ON smart_campus.enrollment          TO 'role_registrar';
GRANT SELECT ON smart_campus.attendance          TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.student             TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.teacher             TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.course              TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.semester            TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.classroom           TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.section             TO 'role_registrar';
GRANT INSERT, UPDATE ON smart_campus.class_session       TO 'role_registrar';
GRANT INSERT, DELETE ON smart_campus.course_prerequisite TO 'role_registrar';
GRANT INSERT, UPDATE, DELETE ON smart_campus.section_meeting TO 'role_registrar';
GRANT INSERT ON smart_campus.enrollment TO 'role_registrar';
GRANT UPDATE (status, enrolled_on) ON smart_campus.enrollment TO 'role_registrar';
GRANT EXECUTE ON PROCEDURE smart_campus.sp_enroll_student TO 'role_registrar';

-- Teacher: views for reading, procedures for writing
GRANT SELECT ON smart_campus.v_teacher_timetable TO 'role_teacher';
GRANT SELECT ON smart_campus.v_teacher_students  TO 'role_teacher';
GRANT SELECT ON smart_campus.v_teacher_sessions  TO 'role_teacher';
GRANT EXECUTE ON PROCEDURE smart_campus.sp_teacher_set_score       TO 'role_teacher';
GRANT EXECUTE ON PROCEDURE smart_campus.sp_teacher_mark_attendance TO 'role_teacher';

-- Student: views only
GRANT SELECT ON smart_campus.v_my_profile    TO 'role_student';
GRANT SELECT ON smart_campus.v_my_timetable  TO 'role_student';
GRANT SELECT ON smart_campus.v_my_grades     TO 'role_student';
GRANT SELECT ON smart_campus.v_my_attendance TO 'role_student';
GRANT SELECT ON smart_campus.v_my_invoices   TO 'role_student';
-- Students enroll only themselves, through a wrapper around Baqir's sp_enroll_student:
GRANT EXECUTE ON PROCEDURE smart_campus.sp_my_enroll TO 'role_student';

-- Finance: invoices, balances, limited student data. Payments are recorded by a procedure (BR-18).
GRANT SELECT, INSERT, UPDATE ON smart_campus.invoice TO 'role_finance';
GRANT SELECT ON smart_campus.payment             TO 'role_finance';
GRANT SELECT ON smart_campus.v_finance_students  TO 'role_finance';
GRANT SELECT ON smart_campus.v_invoice_balance   TO 'role_finance';
-- Payments go through Baqir's sp_pay_invoice (BR-18):
GRANT EXECUTE ON PROCEDURE smart_campus.sp_pay_invoice TO 'role_finance';

-- ============================================================
-- 6. Tests. Connect as each user (mysql -u student_test -p) and run the line.
--    Expected result is in the comment. Take a screenshot of each.
-- ============================================================
-- student_test:   SELECT * FROM v_my_grades;                    -- allowed: only own rows
-- student_test:   SELECT * FROM student;                        -- denied: ERROR 1142 (SELECT command denied)
-- student_test:   UPDATE enrollment SET final_score = 100;      -- denied: ERROR 1142
-- teacher_test:   SELECT * FROM v_teacher_students;             -- allowed: only own sections
-- teacher_test:   CALL sp_teacher_set_score(<enrollment of another teacher>, 90); -- denied: 'Not allowed' error
-- teacher_test:   SELECT * FROM invoice;                        -- denied: ERROR 1142
-- registrar_test: UPDATE enrollment SET final_score = 90;       -- denied: ERROR 1143 (column denied)
-- registrar_test: SELECT * FROM invoice;                        -- denied: ERROR 1142
-- finance_test:   SELECT * FROM v_finance_students;             -- allowed: number, name, department only
-- finance_test:   SELECT email FROM student;                    -- denied: ERROR 1142
-- admin_test:     DELETE FROM student;                          -- denied: ERROR 1142
