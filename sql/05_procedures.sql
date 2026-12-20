-- =====================================================================
-- Stored procedures                                  Phase 4. Owner: Baqir
-- Written against Esa's real schema (sql/01_schema.sql, 16 tables).
--
-- 1) sp_enroll_student(student, section, OUT status, OUT message)
--    Business rules enforced INSIDE the database (checked in this order):
--      R1  student exists and is 'active'
--      R2  section exists
--      R3  the semester's registration window is open today (semester.reg_start..reg_end)
--      R4  not already enrolled (a 'dropped' row is re-activated, BR-02 keeps one row per pair)
--      R5  no overdue unpaid invoice (BR-11: due_date < today AND amount - payments > 0; enrolling only)
--      R6  every prerequisite course was passed (course_prerequisite)
--      R7  the section has a free seat (BR-03)
--      R8  no timetable clash with the student's other active sections (section_meeting periods)
--      R9  credit load of the semester stays within 25 credits (BR-10)
--    p_status: 'ENROLLED' | 'REJECTED' (a rule said no) | 'ERROR' (unexpected, nothing saved)
--
-- 2) sp_pay_invoice(invoice, amount, method, reference, OUT status, OUT message)
--    Records a tuition payment only if it does not exceed the open balance (BR-18).
--
-- Constants confirmed by Esa (group lead): pass mark 60 (BR-13), credit limit 25 per semester (BR-10).
-- BR-11 (overdue unpaid invoice blocks enrolling) is implemented in R5 exactly as Esa described it.
--
-- Why FOR UPDATE: the second of two simultaneous callers waits until the first commits, then
-- sees the new seat count (Phase 5 "last seat"). Lock order is always student, then section,
-- so two calls can never deadlock each other.
-- Run from the mysql client:   SOURCE 05_procedures.sql;     (DELIMITER is a client command)
-- =====================================================================
USE smart_campus;

DROP PROCEDURE IF EXISTS sp_enroll_student;
DROP PROCEDURE IF EXISTS sp_pay_invoice;

DELIMITER $$

CREATE PROCEDURE sp_enroll_student(
    IN  p_student_id INT,
    IN  p_section_id INT,
    OUT p_status     VARCHAR(10),
    OUT p_message    VARCHAR(200)
)
proc: BEGIN
    -- ---- constants confirmed by Esa: BR-13 (pass mark) and BR-10 (credit limit) ----
    DECLARE c_pass_mark   DECIMAL(5,2) DEFAULT 60;   -- BR-13: a prerequisite counts as passed at this score
    DECLARE c_max_credits INT          DEFAULT 25;   -- BR-10: max credits per student per semester

    DECLARE v_student_status VARCHAR(10) DEFAULT NULL;
    DECLARE v_course_id   INT      DEFAULT NULL;
    DECLARE v_semester_id INT      DEFAULT NULL;
    DECLARE v_capacity    INT      DEFAULT NULL;
    DECLARE v_credits     INT      DEFAULT 0;
    DECLARE v_reg_start   DATE     DEFAULT NULL;
    DECLARE v_reg_end     DATE     DEFAULT NULL;
    DECLARE v_old_status  VARCHAR(10) DEFAULT NULL;
    DECLARE v_count       INT      DEFAULT 0;
    DECLARE v_load        INT      DEFAULT 0;

    -- Any unexpected SQL error: undo everything and report it (no half-finished work).
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_status  = 'ERROR';
        SET p_message = 'Unexpected database error. Nothing was saved.';
    END;

    START TRANSACTION;   -- note: this silently COMMITs any transaction already open in the session

    -- R1: student exists and is active. The row is locked, so one student cannot enroll twice at once.
    SELECT status INTO v_student_status FROM student WHERE student_id = p_student_id FOR UPDATE;
    IF v_student_status IS NULL THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Student does not exist.'; LEAVE proc;
    END IF;
    IF v_student_status <> 'active' THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Student is not active.'; LEAVE proc;
    END IF;

    -- R2: section exists. FOR UPDATE locks this section row: other enrollers must wait here.
    SELECT course_id, semester_id, capacity
      INTO v_course_id, v_semester_id, v_capacity
      FROM section WHERE section_id = p_section_id FOR UPDATE;
    IF v_course_id IS NULL THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Section does not exist.'; LEAVE proc;
    END IF;

    -- (plain reads from here on: they start AFTER we own the section lock, so they see the latest data)
    SELECT reg_start, reg_end INTO v_reg_start, v_reg_end FROM semester WHERE semester_id = v_semester_id;
    SELECT credits INTO v_credits FROM course WHERE course_id = v_course_id;

    -- R3: registration window
    IF CURDATE() < v_reg_start OR CURDATE() > v_reg_end THEN
        ROLLBACK; SET p_status = 'REJECTED';
        SET p_message = CONCAT('Registration for this semester is closed (open ', v_reg_start, ' to ', v_reg_end, ').');
        LEAVE proc;
    END IF;

    -- R4: already enrolled?
    SELECT status INTO v_old_status
      FROM enrollment WHERE student_id = p_student_id AND section_id = p_section_id;
    IF v_old_status = 'active' THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Student is already enrolled in this section.'; LEAVE proc;
    END IF;

    -- R5: overdue unpaid invoice (balance = invoice amount - sum of payments)
    SELECT COUNT(*) INTO v_count
      FROM invoice i
     WHERE i.student_id = p_student_id AND i.due_date < CURDATE()
       AND i.amount > (SELECT COALESCE(SUM(p.amount), 0) FROM payment p WHERE p.invoice_id = i.invoice_id);
    IF v_count > 0 THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Student has an overdue unpaid invoice.'; LEAVE proc;
    END IF;

    -- R6: prerequisites. Count the required courses that the student has NOT passed.
    SELECT COUNT(*) INTO v_count
      FROM course_prerequisite cp
     WHERE cp.course_id = v_course_id
       AND NOT EXISTS (SELECT 1
                         FROM enrollment e
                         JOIN section s2 ON s2.section_id = e.section_id
                        WHERE e.student_id = p_student_id AND e.status = 'active'
                          AND s2.course_id = cp.required_course_id
                          AND e.final_score >= c_pass_mark);
    IF v_count > 0 THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Prerequisite course not passed.'; LEAVE proc;
    END IF;

    -- R7: capacity (counted AFTER we hold the section lock, so the count is current)
    SELECT COUNT(*) INTO v_count
      FROM enrollment WHERE section_id = p_section_id AND status = 'active';
    IF v_count >= v_capacity THEN
        ROLLBACK; SET p_status = 'REJECTED';
        SET p_message = CONCAT('Section is full (', v_count, ' of ', v_capacity, ' seats taken).');
        LEAVE proc;
    END IF;

    -- R8: timetable clash. Two meetings clash when they are on the same weekday and their period ranges overlap.
    SELECT COUNT(*) INTO v_count
      FROM enrollment e
      JOIN section s          ON s.section_id = e.section_id AND s.semester_id = v_semester_id
      JOIN section_meeting m  ON m.section_id = s.section_id
      JOIN section_meeting n  ON n.section_id = p_section_id
                             AND n.weekday = m.weekday
                             AND n.start_period <= m.end_period AND m.start_period <= n.end_period
     WHERE e.student_id = p_student_id AND e.status = 'active';
    IF v_count > 0 THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Timetable clash with another enrolled section.'; LEAVE proc;
    END IF;

    -- R9: credit load of this semester after adding this course
    SELECT COALESCE(SUM(c.credits), 0) INTO v_load
      FROM enrollment e
      JOIN section s ON s.section_id = e.section_id AND s.semester_id = v_semester_id
      JOIN course  c ON c.course_id  = s.course_id
     WHERE e.student_id = p_student_id AND e.status = 'active';
    IF v_load + v_credits > c_max_credits THEN
        ROLLBACK; SET p_status = 'REJECTED';
        SET p_message = CONCAT('Credit limit exceeded (', v_load, ' + ', v_credits, ' > ', c_max_credits, ').');
        LEAVE proc;
    END IF;

    -- All rules passed: save the enrollment (or re-activate a dropped one).
    IF v_old_status = 'dropped' THEN
        UPDATE enrollment SET status = 'active', enrolled_on = CURDATE()
         WHERE student_id = p_student_id AND section_id = p_section_id;
    ELSE
        INSERT INTO enrollment (student_id, section_id, enrolled_on, status)
        VALUES (p_student_id, p_section_id, CURDATE(), 'active');
    END IF;

    COMMIT;
    SET p_status  = 'ENROLLED';
    SET p_message = 'Enrollment successful.';
END$$


CREATE PROCEDURE sp_pay_invoice(
    IN  p_invoice_id INT,
    IN  p_amount     DECIMAL(10,2),
    IN  p_method     VARCHAR(20),
    IN  p_reference  VARCHAR(40),
    OUT p_status     VARCHAR(10),
    OUT p_message    VARCHAR(200)
)
pay: BEGIN
    DECLARE v_amount  DECIMAL(10,2) DEFAULT NULL;
    DECLARE v_paid    DECIMAL(10,2) DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_status  = 'ERROR';
        SET p_message = 'Payment refused by a database rule (e.g. invalid method or amount). Nothing was saved.';
    END;

    START TRANSACTION;

    -- Lock the invoice row so two simultaneous payments for the same invoice take turns.
    SELECT amount INTO v_amount FROM invoice WHERE invoice_id = p_invoice_id FOR UPDATE;
    IF v_amount IS NULL THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Invoice does not exist.'; LEAVE pay;
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        ROLLBACK; SET p_status = 'REJECTED'; SET p_message = 'Payment amount must be positive.'; LEAVE pay;
    END IF;

    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payment WHERE invoice_id = p_invoice_id;
    IF v_paid + p_amount > v_amount THEN
        ROLLBACK; SET p_status = 'REJECTED';
        SET p_message = CONCAT('Amount exceeds the open balance of ', v_amount - v_paid, '.');
        LEAVE pay;
    END IF;

    INSERT INTO payment (invoice_id, amount, paid_at, method, reference)
    VALUES (p_invoice_id, p_amount, NOW(), p_method, p_reference);

    COMMIT;
    SET p_status  = 'PAID';
    SET p_message = CONCAT('Payment recorded. Remaining balance: ', v_amount - v_paid - p_amount, '.');
END$$

DELIMITER ;
