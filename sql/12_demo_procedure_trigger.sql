-- =====================================================================
-- Demo of sp_enroll_student, sp_pay_invoice and trg_enrollment_score_audit.   Phase 4. Owner: Baqir
-- Run by hand in Workbench, one numbered block at a time; one screenshot per block:
--   screenshots/phase4_queries/20_proc_success.png, 21_proc_full.png, ...
-- Demo cases come from Esa's seed data (as of 2026-12-08):
--   section 370 = AI101, Spring 2027, capacity 40, 39 taken  -> exactly ONE seat left
--   section 353 = CS201, Spring 2027, capacity 38, 38 taken  -> FULL
--   students 2 and 4 are eligible for section 370; student 1 has an overdue invoice;
--   student 38 is inactive. Spring 2027 registration window: 2026-11-30 .. 2027-02-28.
-- The script is repeatable: it removes only the rows it created.
-- =====================================================================
USE smart_campus;

-- 0. Clean start (only the demo rows) and remember the audit log size so we never touch Esa's 398 old rows
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id IN (370,398,353);
SET @audit_base := (SELECT COALESCE(MAX(audit_id),0) FROM grade_audit);
SELECT * FROM v_section_seats WHERE section_id IN (353,370);        -- 370: 1 seat left, 353: 0  [SCREENSHOT]

-- 1. SUCCESS: student 2 takes the last seat of section 370
CALL sp_enroll_student(2, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- ENROLLED
SELECT * FROM v_section_seats WHERE section_id = 370;                -- seats_left now 0

-- 2. FAILURE: section 370 is now full (student 4 is eligible otherwise)
CALL sp_enroll_student(4, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Section is full (40 of 40)

-- 3. FAILURE: section 353 was already full (student 2 passed its prerequisite)
CALL sp_enroll_student(2, 353, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Section is full (38 of 38)

-- 4. FAILURE: same student again
CALL sp_enroll_student(2, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: already enrolled

-- 5. FAILURE: prerequisite not passed (student 4 has not passed the prerequisite of CS201)
CALL sp_enroll_student(4, 353, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Prerequisite course not passed

-- 6. FAILURE: overdue unpaid invoice (student 1) and inactive student (38)
CALL sp_enroll_student(1, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: overdue unpaid invoice
CALL sp_enroll_student(38, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Student is not active

-- 7. FAILURE: unknown student / unknown section
CALL sp_enroll_student(999999, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Student does not exist
CALL sp_enroll_student(4, 999999, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Section does not exist

-- 8. FAILURE: registration window closed (Fall 2026 registration ended 2026-09-20)
SET @fall_section := (SELECT MIN(section_id) FROM section WHERE semester_id = 3);
CALL sp_enroll_student(4, @fall_section, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Registration ... closed

-- 9. FAILURE: timetable clash. Student 2 now has section 370 (Friday periods 5-6).
--    Section 398 is also on Friday, periods 5-6 (and student 2 meets its prerequisite).
CALL sp_enroll_student(2, 398, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: Timetable clash

-- 10. Re-enroll after drop: student 2 drops section 370, then enrolls again
UPDATE enrollment SET status = 'dropped' WHERE student_id = 2 AND section_id = 370;
CALL sp_enroll_student(2, 370, @status, @msg);
SELECT @status AS status, @msg AS message;                           -- ENROLLED (row re-activated)
SELECT COUNT(*) AS rows_for_student2_in_370 FROM enrollment WHERE student_id = 2 AND section_id = 370;   -- 1

-- 11. TRIGGER: change a score and look at the audit log (a running Fall 2026 enrollment, score still NULL)
SET @eid := (SELECT MIN(e.enrollment_id) FROM enrollment e JOIN section s USING (section_id)
             WHERE s.semester_id = 3 AND e.status = 'active');
SELECT enrollment_id, final_score FROM enrollment WHERE enrollment_id = @eid;
UPDATE enrollment SET final_score = 91.50 WHERE enrollment_id = @eid;
UPDATE enrollment SET final_score = 91.50 WHERE enrollment_id = @eid;     -- same value again: NO new audit row
UPDATE enrollment SET enrolled_on = enrolled_on WHERE enrollment_id = @eid;   -- other column: NO audit row
SELECT * FROM grade_audit WHERE audit_id > @audit_base ORDER BY audit_id;     -- exactly one row: NULL -> 91.50

-- 12. The CHECK constraint still protects scores (the trigger never sees a rejected update)
UPDATE enrollment SET final_score = 150 WHERE enrollment_id = @eid;       -- ERROR 3819 chk_enrollment_score
SELECT COUNT(*) AS new_audit_rows FROM grade_audit WHERE audit_id > @audit_base;   -- still 1

-- 13. Tuition payment procedure (uses the first invoice that still has a balance)
SET @inv := (SELECT invoice_id FROM v_invoice_balance WHERE balance > 0 ORDER BY invoice_id LIMIT 1);
SELECT * FROM v_invoice_balance WHERE invoice_id = @inv;
CALL sp_pay_invoice(@inv, 100, 'cash', 'BAQIR-DEMO', @status, @msg);
SELECT @status AS status, @msg AS message;                           -- PAID
CALL sp_pay_invoice(@inv, 99999999, 'cash', 'BAQIR-DEMO', @status, @msg);
SELECT @status AS status, @msg AS message;                           -- REJECTED: exceeds the open balance
CALL sp_pay_invoice(@inv, 10, 'bitcoin', 'BAQIR-DEMO', @status, @msg);
SELECT @status AS status, @msg AS message;                           -- ERROR (method rejected by CHECK)
SELECT * FROM v_invoice_balance WHERE invoice_id = @inv;             -- paid went up by exactly 100

-- 14. Clean up (restore everything this demo changed)
UPDATE enrollment SET final_score = NULL WHERE enrollment_id = @eid;
DELETE FROM grade_audit WHERE audit_id > @audit_base;
DELETE FROM payment WHERE reference = 'BAQIR-DEMO';
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id IN (370,398,353);
