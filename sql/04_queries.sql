-- =====================================================================
-- Phase 4. Owner: Baqir.   14 queries (the brief asks for 8+), 4 views, 3 rule checks.
-- Written for Esa's real schema (sql/01_schema.sql) and seed data (sql/02_data.sql).
-- Each query starts with the campus QUESTION it answers and the SQL feature it shows.
-- Run by hand, one block at a time in Workbench (click inside it, press Ctrl+Enter) and take
-- one screenshot per query:  screenshots/phase4_queries/01_q01_timetable.png ...
-- Semesters in the seed data: 1 Fall 2025, 2 Spring 2026 (both graded), 3 Fall 2026 (running,
-- scores still NULL), 4 Spring 2027 (registration open since 2026-11-30).
-- =====================================================================
USE smart_campus;

-- ---------------------------------------------------------------------
-- VIEWS (created first because some queries use them)
-- ---------------------------------------------------------------------

-- V1: one row per section with seats taken / left (BR-03). Also useful for the demo app.
CREATE OR REPLACE VIEW v_section_seats AS
SELECT s.section_id, c.course_code, c.title, m.name AS semester, s.section_no,
       s.capacity,
       COUNT(e.enrollment_id)               AS seats_taken,
       CAST(s.capacity AS SIGNED) - COUNT(e.enrollment_id)  AS seats_left   -- CAST: capacity is UNSIGNED, over-booking must show as a negative number
FROM section s
JOIN course   c ON c.course_id   = s.course_id
JOIN semester m ON m.semester_id = s.semester_id
LEFT JOIN enrollment e ON e.section_id = s.section_id AND e.status = 'active'
GROUP BY s.section_id, c.course_code, c.title, m.name, s.section_no, s.capacity;

-- V2: transcript = every scored enrollment of every student
CREATE OR REPLACE VIEW v_student_transcript AS
SELECT st.student_id, st.student_no, st.name AS student_name, st.department_id,
       m.name AS semester, c.course_code, c.title, c.credits, e.final_score
FROM enrollment e
JOIN student  st ON st.student_id  = e.student_id
JOIN section  s  ON s.section_id   = e.section_id
JOIN course   c  ON c.course_id    = s.course_id
JOIN semester m  ON m.semester_id  = s.semester_id
WHERE e.final_score IS NOT NULL;

-- V3: invoice balance = invoice amount - sum of its payments (BR-18, FR-12)
CREATE OR REPLACE VIEW v_invoice_balance AS
SELECT i.invoice_id, i.student_id, m.name AS semester, i.amount, i.due_date,
       COALESCE(SUM(p.amount), 0)              AS paid,
       i.amount - COALESCE(SUM(p.amount), 0)   AS balance
FROM invoice i
JOIN semester m ON m.semester_id = i.semester_id
LEFT JOIN payment p ON p.invoice_id = i.invoice_id
GROUP BY i.invoice_id, i.student_id, m.name, i.amount, i.due_date;

-- V4: transparent "at risk" rule (no machine learning): attendance < 75% OR average score < 60
-- over the semesters that already have final scores. Roadmap extra "AI-major at-risk view".
CREATE OR REPLACE VIEW v_at_risk_student AS
SELECT st.student_id, st.student_no, st.name AS student_name,
       ROUND(100 * AVG(a.mark IN ('present','late','excused')), 1) AS attendance_pct,
       ROUND(AVG(e.final_score), 1)                               AS avg_score
FROM student st
JOIN enrollment e ON e.student_id = st.student_id AND e.final_score IS NOT NULL
JOIN attendance a ON a.enrollment_id = e.enrollment_id
GROUP BY st.student_id, st.student_no, st.name
HAVING attendance_pct < 75 OR avg_score < 60;

-- ---------------------------------------------------------------------
-- Q1  [JOIN, 6 tables]  What is the weekly timetable of student 1 in Fall 2026?
-- ---------------------------------------------------------------------
SELECT ELT(sm.weekday,'Mon','Tue','Wed','Thu','Fri','Sat','Sun') AS day,
       CONCAT('period ', sm.start_period, '-', sm.end_period)     AS periods,
       c.course_code, c.title, t.name AS teacher,
       CONCAT(r.building, ' ', r.room_no)                         AS room
FROM enrollment e
JOIN section         s  ON s.section_id   = e.section_id
JOIN semester        m  ON m.semester_id  = s.semester_id AND m.name = 'Fall 2026'
JOIN section_meeting sm ON sm.section_id  = s.section_id
JOIN course          c  ON c.course_id    = s.course_id
JOIN teacher         t  ON t.teacher_id   = s.teacher_id
JOIN classroom       r  ON r.classroom_id = sm.classroom_id
WHERE e.student_id = 1 AND e.status = 'active'
ORDER BY sm.weekday, sm.start_period;

-- ---------------------------------------------------------------------
-- Q2  [VIEW + filter]  Which Spring 2027 sections are nearly full (<= 3 seats left)?
--     (registration is open now, so this is what students are racing for)
-- ---------------------------------------------------------------------
SELECT section_id, course_code, title, seats_taken, capacity, seats_left
FROM v_section_seats
WHERE semester = 'Spring 2027' AND seats_left <= 3
ORDER BY seats_left, course_code;

-- ---------------------------------------------------------------------
-- Q3  [LEFT JOIN ... IS NULL]  Which active students have NOT registered for any
--     Spring 2027 section yet? (registrar follow-up list, first 20)
-- ---------------------------------------------------------------------
SELECT st.student_id, st.student_no, st.name, d.code AS department
FROM student st
JOIN department d ON d.department_id = st.department_id
LEFT JOIN (SELECT e.student_id
           FROM enrollment e
           JOIN section  s ON s.section_id  = e.section_id
           JOIN semester m ON m.semester_id = s.semester_id AND m.name = 'Spring 2027'
           WHERE e.status = 'active'
           GROUP BY e.student_id) reg ON reg.student_id = st.student_id
WHERE st.status = 'active' AND reg.student_id IS NULL
ORDER BY st.student_id
LIMIT 20;

-- ---------------------------------------------------------------------
-- Q4  [GROUP BY + HAVING + aggregates]  Which courses had an average score below 70
--     in Spring 2026, with how many students, lowest and highest score?
-- ---------------------------------------------------------------------
SELECT course_code, title, COUNT(*) AS students, ROUND(AVG(final_score),1) AS avg_score,
       MIN(final_score) AS lowest, MAX(final_score) AS highest
FROM v_student_transcript
WHERE semester = 'Spring 2026'
GROUP BY course_code, title
HAVING AVG(final_score) < 70
ORDER BY avg_score
LIMIT 15;

-- ---------------------------------------------------------------------
-- Q5  [SCALAR SUBQUERY]  Which students have an average score above the university average?
--     (top 15)
-- ---------------------------------------------------------------------
SELECT student_no, student_name, ROUND(AVG(final_score),1) AS avg_score
FROM v_student_transcript
GROUP BY student_id, student_no, student_name
HAVING AVG(final_score) > (SELECT AVG(final_score) FROM enrollment WHERE final_score IS NOT NULL)
ORDER BY avg_score DESC, student_no
LIMIT 15;

-- ---------------------------------------------------------------------
-- Q6  [CTE (WITH)]  How does each department compare? (students, average score, pass rate)
--     A pass is a final score of 60 or more.
-- ---------------------------------------------------------------------
WITH dept_scores AS (
    SELECT department_id, student_id, final_score FROM v_student_transcript
)
SELECT d.name AS department,
       COUNT(DISTINCT ds.student_id)              AS students_with_scores,
       ROUND(AVG(ds.final_score), 1)              AS avg_score,
       ROUND(100 * AVG(ds.final_score >= 60), 1)  AS pass_rate_pct
FROM department d
JOIN dept_scores ds ON ds.department_id = d.department_id
GROUP BY d.department_id, d.name
ORDER BY avg_score DESC;

-- ---------------------------------------------------------------------
-- Q7  [WINDOW: RANK() OVER PARTITION]  Who are the top 3 students in each department?
-- ---------------------------------------------------------------------
WITH ranked AS (
    SELECT d.name AS department, t.student_name, ROUND(AVG(t.final_score),1) AS avg_score,
           COUNT(*) AS courses,
           RANK() OVER (PARTITION BY d.department_id ORDER BY AVG(t.final_score) DESC) AS dept_rank
    FROM v_student_transcript t
    JOIN department d ON d.department_id = t.department_id
    GROUP BY d.department_id, d.name, t.student_id, t.student_name
    HAVING COUNT(*) >= 4                        -- only students with at least 4 scored courses
)
SELECT * FROM ranked WHERE dept_rank <= 3 ORDER BY department, dept_rank, student_name;

-- ---------------------------------------------------------------------
-- Q8  [WINDOW: running total SUM() OVER]  How did tuition income grow month by month?
-- ---------------------------------------------------------------------
SELECT month, payments, monthly_total,
       SUM(monthly_total) OVER (ORDER BY month) AS cumulative_total
FROM (SELECT DATE_FORMAT(paid_at, '%Y-%m') AS month, COUNT(*) AS payments, SUM(amount) AS monthly_total
      FROM payment GROUP BY DATE_FORMAT(paid_at, '%Y-%m')) m
ORDER BY month;

-- ---------------------------------------------------------------------
-- Q9  [CASE-style counting inside an aggregate]  Which 10 Spring 2026 sections have the
--     lowest attendance rate?
-- ---------------------------------------------------------------------
SELECT s.section_id, c.course_code, s.section_no,
       COUNT(*)                                   AS marks,
       SUM(a.mark = 'present')                    AS present,
       SUM(a.mark = 'late')                       AS late,
       SUM(a.mark = 'excused')                    AS excused,
       SUM(a.mark = 'absent')                     AS absent,
       ROUND(100 * SUM(a.mark IN ('present','late')) / COUNT(*), 1) AS attended_pct
FROM attendance a
JOIN section  s ON s.section_id  = a.section_id
JOIN semester m ON m.semester_id = s.semester_id AND m.name = 'Spring 2026'
JOIN course   c ON c.course_id   = s.course_id
GROUP BY s.section_id, c.course_code, s.section_no
ORDER BY attended_pct, s.section_id
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q10 [JOIN + COUNT DISTINCT]  How heavy is each teacher's workload in Fall 2026?
--     (sections, students taught, weekly teaching periods) top 10
-- ---------------------------------------------------------------------
SELECT t.name AS teacher, COUNT(DISTINCT s.section_id) AS sections,
       COUNT(DISTINCT e.enrollment_id)                 AS student_seats,
       (SELECT SUM(sm.end_period - sm.start_period + 1)
          FROM section s2 JOIN section_meeting sm ON sm.section_id = s2.section_id
         WHERE s2.teacher_id = t.teacher_id AND s2.semester_id = m.semester_id) AS weekly_periods
FROM teacher t
JOIN section  s ON s.teacher_id = t.teacher_id
JOIN semester m ON m.semester_id = s.semester_id AND m.name = 'Fall 2026'
LEFT JOIN enrollment e ON e.section_id = s.section_id AND e.status = 'active'
GROUP BY t.teacher_id, t.name, m.semester_id
ORDER BY student_seats DESC, t.name
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q11 [VIEW + calculation]  Which students have OVERDUE unpaid tuition (largest debt first)?
--     (these students are blocked from enrolling by rule R5 of sp_enroll_student)
-- ---------------------------------------------------------------------
SELECT st.student_no, st.name, b.semester, b.amount, b.paid, b.balance, b.due_date,
       DATEDIFF(CURDATE(), b.due_date) AS days_overdue
FROM v_invoice_balance b
JOIN student st ON st.student_id = b.student_id
WHERE b.balance > 0 AND b.due_date < CURDATE()
ORDER BY b.balance DESC, st.student_no
LIMIT 20;

-- ---------------------------------------------------------------------
-- Q12 [NOT EXISTS (correlated subquery)]  Which courses have NO section in Spring 2027?
-- ---------------------------------------------------------------------
SELECT c.course_code, c.title, d.code AS department
FROM course c
JOIN department d ON d.department_id = c.department_id
WHERE NOT EXISTS (SELECT 1 FROM section s
                  JOIN semester m ON m.semester_id = s.semester_id
                  WHERE s.course_id = c.course_id AND m.name = 'Spring 2027')
ORDER BY c.course_code;

-- ---------------------------------------------------------------------
-- Q13 [VIEW]  Which students are at risk (low attendance or low scores)? worst first
-- ---------------------------------------------------------------------
SELECT * FROM v_at_risk_student ORDER BY avg_score, attendance_pct LIMIT 20;

-- ---------------------------------------------------------------------
-- Q14 [JOIN + GROUP BY + SELF-REFERENCE]  Which courses are prerequisites of which?
--     and how many Spring 2027 seats do the dependent courses have?
-- ---------------------------------------------------------------------
SELECT req.course_code AS prerequisite, c.course_code AS course, c.title,
       COALESCE(SUM(vs.capacity), 0) AS spring_2027_capacity
FROM course_prerequisite cp
JOIN course req ON req.course_id = cp.required_course_id
JOIN course c   ON c.course_id   = cp.course_id
LEFT JOIN v_section_seats vs ON vs.course_code = c.course_code AND vs.semester = 'Spring 2027'
GROUP BY req.course_code, c.course_code, c.title
ORDER BY req.course_code, c.course_code;

-- ---------------------------------------------------------------------
-- RULE CHECKS (tests, not reports): every one must return 0 rows.
-- If rows appear, the data (or the enrollment procedure) broke a business rule.
-- ---------------------------------------------------------------------
-- RC1: a student with two active sections that overlap in time (same semester, weekday, periods)
SELECT e1.student_id, s1.section_id AS section_a, s2.section_id AS section_b
FROM enrollment e1
JOIN enrollment e2 ON e2.student_id = e1.student_id AND e2.enrollment_id > e1.enrollment_id
JOIN section s1 ON s1.section_id = e1.section_id
JOIN section s2 ON s2.section_id = e2.section_id AND s2.semester_id = s1.semester_id
JOIN section_meeting m1 ON m1.section_id = s1.section_id
JOIN section_meeting m2 ON m2.section_id = s2.section_id AND m2.weekday = m1.weekday
                       AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period
WHERE e1.status = 'active' AND e2.status = 'active';

-- RC2: a classroom used by two different sections at the same time (BR-08)
SELECT m1.classroom_id, m1.section_id AS section_a, m2.section_id AS section_b, m1.weekday
FROM section_meeting m1
JOIN section s1 ON s1.section_id = m1.section_id
JOIN section_meeting m2 ON m2.classroom_id = m1.classroom_id AND m2.weekday = m1.weekday
                       AND m2.meeting_id > m1.meeting_id
                       AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period
JOIN section s2 ON s2.section_id = m2.section_id AND s2.semester_id = s1.semester_id;

-- RC3: a teacher teaching two sections at the same time (BR-09)
SELECT s1.teacher_id, s1.section_id AS section_a, s2.section_id AS section_b, m1.weekday
FROM section s1
JOIN section s2 ON s2.teacher_id = s1.teacher_id AND s2.semester_id = s1.semester_id
               AND s2.section_id > s1.section_id
JOIN section_meeting m1 ON m1.section_id = s1.section_id
JOIN section_meeting m2 ON m2.section_id = s2.section_id AND m2.weekday = m1.weekday
                       AND m1.start_period <= m2.end_period AND m2.start_period <= m1.end_period;

-- RC4: a section with more active students than its capacity (BR-03)
SELECT section_id, capacity, seats_taken FROM v_section_seats WHERE seats_taken > capacity;
