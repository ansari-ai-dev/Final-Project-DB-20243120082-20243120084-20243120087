#!/usr/bin/env python3
"""Check that the database REJECTS bad data and ACCEPTS good data.

Run after the database is built:   python scripts/test_constraints.py
Every test runs inside a transaction that is rolled back, so no data changes.
"EXPECT FAIL" tests must be rejected by MySQL; "EXPECT OK" tests are positive controls.
Take a screenshot of the final table as evidence (rubric: Implementation).
"""
import getpass
import sys

# (rule, description, expectation, SQL). Uses fixed ids that exist in the generated data:
# enrollment 1 is an active, scored enrollment; department 1 and student 1 have child rows.
TESTS = [
    ("BR-01", "duplicate student number", "FAIL",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S0001', 'Test', 'M', 'dup1@campus.example', '2026-01-01', 'active', 1)"),
    ("BR-01", "duplicate student e-mail", "FAIL",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S9999', 'Test', 'M', 's0001@campus.example', '2026-01-01', 'active', 1)"),
    ("domain", "gender outside M/F", "FAIL",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S9998', 'Test', 'X', 'x@campus.example', '2026-01-01', 'active', 1)"),
    ("domain", "student status outside active/inactive", "FAIL",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S9997', 'Test', 'F', 'y@campus.example', '2026-01-01', 'gone', 1)"),
    ("FK", "student in a department that does not exist", "FAIL",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S9996', 'Test', 'F', 'z@campus.example', '2026-01-01', 'active', 999)"),
    ("domain", "course with 0 credits", "FAIL",
     "INSERT INTO course (course_code, title, credits, department_id) VALUES ('ZZ100', 'Test', 0, 1)"),
    ("BR-01", "duplicate course code", "FAIL",
     "INSERT INTO course (course_code, title, credits, department_id) VALUES ('DB301', 'Test', 3, 1)"),
    ("domain", "course that is its own prerequisite", "FAIL",
     "INSERT INTO course_prerequisite (course_id, required_course_id) VALUES (1, 1)"),
    ("key", "same prerequisite listed twice", "FAIL",
     "INSERT INTO course_prerequisite (course_id, required_course_id) "
     "SELECT course_id, required_course_id FROM course_prerequisite ORDER BY course_id LIMIT 1"),
    ("domain", "semester ends before it starts", "FAIL",
     "INSERT INTO semester (name, start_date, end_date, reg_start, reg_end) "
     "VALUES ('Bad 2030', '2030-06-01', '2030-01-01', '2029-12-01', '2029-12-15')"),
    ("domain", "classroom with 0 seats", "FAIL",
     "INSERT INTO classroom (building, room_no, capacity) VALUES ('Building Z', '1', 0)"),
    ("key", "same room added twice", "FAIL",
     "INSERT INTO classroom (building, room_no, capacity) VALUES ('Building A', '101', 30)"),
    ("key", "same section number twice for a course and semester", "FAIL",
     "INSERT INTO section (course_id, semester_id, section_no, teacher_id, capacity) "
     "SELECT course_id, semester_id, section_no, teacher_id, capacity FROM section ORDER BY section_id LIMIT 1"),
    ("domain", "section with 0 seats", "FAIL",
     "INSERT INTO section (course_id, semester_id, section_no, teacher_id, capacity) VALUES (1, 4, 99, 1, 0)"),
    ("domain", "meeting on weekday 8", "FAIL",
     "INSERT INTO section_meeting (section_id, classroom_id, weekday, start_period, end_period) VALUES (1, 1, 8, 1, 2)"),
    ("domain", "meeting that ends before it starts", "FAIL",
     "INSERT INTO section_meeting (section_id, classroom_id, weekday, start_period, end_period) VALUES (1, 1, 1, 5, 3)"),
    ("BR-02", "student enrolled twice in the same section", "FAIL",
     "INSERT INTO enrollment (student_id, section_id, enrolled_on, status, final_score) "
     "SELECT student_id, section_id, '2026-01-01', 'active', NULL FROM enrollment ORDER BY enrollment_id LIMIT 1"),
    ("BR-13", "score above 100", "FAIL",
     "UPDATE enrollment SET final_score = 101 WHERE enrollment_id = 1"),
    ("BR-13", "negative score", "FAIL",
     "UPDATE enrollment SET final_score = -1 WHERE enrollment_id = 1"),
    ("BR-19", "dropped enrollment that still has a score", "FAIL",
     "UPDATE enrollment SET status = 'dropped' WHERE enrollment_id = 1"),
    ("BR-15", "invalid attendance mark", "FAIL",
     "INSERT INTO attendance (enrollment_id, session_id, section_id, mark) "
     "SELECT e.enrollment_id, s.session_id, e.section_id, 'sleeping' FROM enrollment e "
     "JOIN class_session s ON s.section_id = e.section_id "
     "WHERE e.enrollment_id = (SELECT MAX(enrollment_id) FROM enrollment) ORDER BY s.session_id LIMIT 1"),
    ("BR-15", "second attendance mark for the same enrollment and session", "FAIL",
     "INSERT INTO attendance (enrollment_id, session_id, section_id, mark) "
     "SELECT enrollment_id, session_id, section_id, 'present' FROM attendance ORDER BY enrollment_id, session_id LIMIT 1"),
    ("BR-16", "attendance for a session of a different section", "FAIL",
     "INSERT INTO attendance (enrollment_id, session_id, section_id, mark) "
     "SELECT e.enrollment_id, s.session_id, e.section_id, 'present' FROM enrollment e "
     "JOIN class_session s ON s.section_id <> e.section_id "
     "WHERE e.enrollment_id = (SELECT MAX(enrollment_id) FROM enrollment) ORDER BY s.session_id LIMIT 1"),
    ("BR-17", "invoice with amount 0", "FAIL",
     "INSERT INTO invoice (student_id, semester_id, amount, issue_date, due_date) "
     "VALUES (1, 4, 0, '2026-12-01', '2026-12-31')"),
    ("domain", "invoice due before it was issued", "FAIL",
     "INSERT INTO invoice (student_id, semester_id, amount, issue_date, due_date) "
     "VALUES (1, 4, 100, '2026-12-31', '2026-12-01')"),
    ("FR-11", "second invoice for the same student and semester", "FAIL",
     "INSERT INTO invoice (student_id, semester_id, amount, issue_date, due_date) "
     "SELECT student_id, semester_id, 100, '2026-12-01', '2026-12-31' FROM invoice ORDER BY invoice_id LIMIT 1"),
    ("BR-17", "negative payment", "FAIL",
     "INSERT INTO payment (invoice_id, amount, paid_at, method, reference) "
     "VALUES (1, -5, '2026-12-01 10:00:00', 'cash', NULL)"),
    ("domain", "payment method not allowed", "FAIL",
     "INSERT INTO payment (invoice_id, amount, paid_at, method, reference) "
     "VALUES (1, 5, '2026-12-01 10:00:00', 'barter', NULL)"),
    ("FK", "payment for an invoice that does not exist", "FAIL",
     "INSERT INTO payment (invoice_id, amount, paid_at, method, reference) "
     "VALUES (999999, 5, '2026-12-01 10:00:00', 'cash', NULL)"),
    ("FR-13", "student account with no student", "FAIL",
     "INSERT INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) "
     "VALUES ('bad1', 'x', 'student', 'active', NULL, NULL)"),
    ("FR-13", "account linked to both a student and a teacher", "FAIL",
     "INSERT INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) "
     "VALUES ('bad2', 'x', 'student', 'active', 1, 1)"),
    ("FR-13", "registrar account linked to a student", "FAIL",
     "INSERT INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) "
     "VALUES ('bad3', 'x', 'registrar', 'active', 1, NULL)"),
    ("BR-01", "duplicate login name", "FAIL",
     "INSERT INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) "
     "VALUES ('admin', 'x', 'finance', 'active', NULL, NULL)"),
    ("FR-13", "second account for the same student", "FAIL",
     "INSERT INTO user_account (login_name, password_hash, role, status, student_id, teacher_id) "
     "VALUES ('bad4', 'x', 'student', 'active', 1, NULL)"),
    ("BR-14", "grade audit row without the user who changed it", "FAIL",
     "INSERT INTO grade_audit (enrollment_id, old_score, new_score, changed_by, changed_at) "
     "VALUES (1, 50, 60, NULL, '2026-12-01 10:00:00')"),
    ("BR-19", "delete a department that has students", "FAIL",
     "DELETE FROM department WHERE department_id = 1"),
    ("BR-19", "delete a student who has enrollments", "FAIL",
     "DELETE FROM student WHERE student_id = 1"),
    ("positive", "valid new student is accepted", "OK",
     "INSERT INTO student (student_no, name, gender, email, enrolled_on, status, department_id) "
     "VALUES ('S9990', 'Test Student', 'F', 'good@campus.example', '2026-12-01', 'active', 1)"),
    ("positive", "valid attendance mark is accepted", "OK",
     "INSERT INTO attendance (enrollment_id, session_id, section_id, mark) "
     "SELECT e.enrollment_id, s.session_id, e.section_id, 'present' FROM enrollment e "
     "JOIN class_session s ON s.section_id = e.section_id "
     "WHERE e.enrollment_id = (SELECT MAX(enrollment_id) FROM enrollment) ORDER BY s.session_id LIMIT 1"),
    ("positive", "valid payment is accepted", "OK",
     "INSERT INTO payment (invoice_id, amount, paid_at, method, reference) "
     "VALUES (1, 1.00, '2026-12-01 10:00:00', 'cash', 'TEST')"),
]


def run(conn, errors_module):
    """Run every test; return a list of (rule, description, expectation, outcome, detail)."""
    results = []
    cur = conn.cursor()
    for rule, desc, expect, sql in TESTS:
        try:
            cur.execute(sql)
            got, detail = "OK", ""
        except errors_module.Error as err:
            got = "FAIL"
            detail = f"{getattr(err, 'errno', '')} {str(err)[:70]}"
        finally:
            conn.rollback()
        results.append((rule, desc, expect, "PASS" if got == expect else "WRONG", detail))
    return results


def main():
    try:
        import mysql.connector
    except ImportError:
        sys.exit("Missing package. Run: py -3.11 -m pip install -r requirements.txt")
    user = input("MySQL user [root]: ").strip() or "root"
    password = getpass.getpass("MySQL password (hidden): ")
    try:
        conn = mysql.connector.connect(host="127.0.0.1", port=3306, user=user, password=password,
                                       database="smart_campus", autocommit=False)
    except mysql.connector.Error as err:
        sys.exit(f"Connection failed: {err}")
    results = run(conn, mysql.connector)
    print(f"{'rule':9}{'result':7}{'expected':10}{'what is tested':58}MySQL answer")
    for rule, desc, expect, outcome, detail in results:
        print(f"{rule:9}{outcome:7}{'reject' if expect == 'FAIL' else 'accept':10}{desc:58}{detail}")
    bad = [r for r in results if r[3] != "PASS"]
    print(f"\n{len(results) - len(bad)} of {len(results)} tests passed")
    conn.close()
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
