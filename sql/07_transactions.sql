-- =====================================================================
-- Phase 5, part 1: TRANSACTIONS and ACID               Owner: Baqir
-- Scenario 1: two students compete for the LAST SEAT   (two Workbench tabs = Session A / Session B)
-- Scenario 2: tuition payment with COMMIT, ROLLBACK and SAVEPOINT (one tab)
-- ACID summary at the end (Atomicity, Consistency, Isolation, Durability) with where each is shown.
-- Open TWO query tabs in Workbench; in BOTH run first:   USE smart_campus;
-- Run the steps in the numbered order, one statement at a time (Ctrl+Enter), switching tabs as told.
-- Take a screenshot after every step marked [SCREENSHOT].
-- Automatic version of Scenario 1:  py -3.11 scripts/concurrency_demo.py race-unsafe | race-safe | race-proc
-- Demo data (Esa's seed, as of 2026-12-08): section 370 (AI101, Spring 2027) has capacity 40 and
-- 39 active students = ONE seat left. Students 2 and 4 are eligible and not enrolled in it.
-- =====================================================================
USE smart_campus;

-- =====================================================================
-- SCENARIO 1A  The BUG: check first, insert later, no lock  (over-booking)
-- =====================================================================
-- STEP 0  (either tab) reset to the starting state (removes only the two demo rows)
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id = 370;
SELECT capacity, (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active') AS taken
FROM section WHERE section_id = 370;                                   -- capacity 40, taken 39  [SCREENSHOT]

-- STEP 1  SESSION A
START TRANSACTION;
SELECT capacity - (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active') AS seats_left
FROM section WHERE section_id = 370;                                   -- 1  (A thinks: one seat left)

-- STEP 2  SESSION B  (before A has inserted anything)
START TRANSACTION;
SELECT capacity - (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active') AS seats_left
FROM section WHERE section_id = 370;                                   -- 1  (B ALSO thinks one seat is left)

-- STEP 3  SESSION A
INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (2, 370, CURDATE());
COMMIT;

-- STEP 4  SESSION B
INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (4, 370, CURDATE());
COMMIT;

-- STEP 5  (either tab) the rule "capacity 40" (BR-03) is broken
SELECT capacity, (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active') AS taken
FROM section WHERE section_id = 370;                                   -- capacity 40, taken 41  OVER-BOOKED [SCREENSHOT]
SELECT * FROM v_section_seats WHERE section_id = 370;                  -- seats_left = -1
-- (the rule check RC4 at the end of 04_queries.sql would now return a row)

-- =====================================================================
-- SCENARIO 1B  The FIX: lock the section row with SELECT ... FOR UPDATE
-- =====================================================================
-- STEP 6  (either tab) reset
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id = 370;

-- STEP 7  SESSION A
START TRANSACTION;
SELECT capacity FROM section WHERE section_id = 370 FOR UPDATE;        -- A now owns the lock on this row
SELECT COUNT(*) AS taken FROM enrollment WHERE section_id = 370 AND status = 'active';   -- 39 -> a seat is free

-- STEP 8  SESSION B
START TRANSACTION;
SELECT capacity FROM section WHERE section_id = 370 FOR UPDATE;
-- B's tab now shows "Running..." and WAITS. That is the lock working.   [SCREENSHOT of the waiting tab]

-- STEP 9  SESSION A   (while B is still waiting; optional: in a THIRD tab run
--                      SELECT * FROM performance_schema.data_lock_waits;  to see who waits for whom)
INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (2, 370, CURDATE());
COMMIT;                                                                 -- the lock is released

-- STEP 10 SESSION B   (its SELECT ... FOR UPDATE finishes by itself, right after A's COMMIT)
SELECT COUNT(*) AS taken FROM enrollment WHERE section_id = 370 AND status = 'active';   -- 40 -> FULL
-- B sees the seat is gone, so B does NOT insert:
ROLLBACK;

-- STEP 11 (either tab) the rule holds
SELECT capacity, (SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active') AS taken
FROM section WHERE section_id = 370;                                   -- capacity 40, taken 40  [SCREENSHOT]

-- =====================================================================
-- SCENARIO 1C  Same race, but through the stored procedure (lock + all 9 rules inside)
-- =====================================================================
-- STEP 12 reset, then run it in two tabs or use the Python demo (race-proc) to make them collide:
--   SESSION A: CALL sp_enroll_student(2, 370, @s, @m); SELECT @s, @m;   -> ENROLLED
--   SESSION B: CALL sp_enroll_student(4, 370, @s, @m); SELECT @s, @m;   -> REJECTED (full)
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id = 370;
CALL sp_enroll_student(2, 370, @s, @m); SELECT @s AS status, @m AS message;     -- ENROLLED
CALL sp_enroll_student(4, 370, @s, @m); SELECT @s AS status, @m AS message;     -- REJECTED
DELETE FROM enrollment WHERE student_id IN (2,4) AND section_id = 370;          -- clean up

-- =====================================================================
-- SCENARIO 2  Tuition payment: COMMIT, ROLLBACK, SAVEPOINT       (one tab)
-- In Esa's design an invoice has NO "amount_paid" column: the balance is computed
-- (invoice.amount minus the sum of its payments, BR-18; see view v_invoice_balance).
-- So "paying" is one INSERT into payment, and a transaction is useful when several payments
-- (installments) must succeed or fail together. All demo rows carry reference 'BAQIR-DEMO'.
-- =====================================================================
-- STEP 20 choose the demo invoice (the first one with a balance of at least 3000) and look at it
SET @inv := (SELECT invoice_id FROM v_invoice_balance WHERE balance >= 3000 ORDER BY invoice_id LIMIT 1);
DELETE FROM payment WHERE reference LIKE 'BAQIR-DEMO%';                       -- clean start
SELECT * FROM v_invoice_balance WHERE invoice_id = @inv;                      -- note the balance  [SCREENSHOT]

-- 2A  SUCCESS -> COMMIT
START TRANSACTION;
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, 500, NOW(), 'alipay', 'BAQIR-DEMO-A');
SELECT balance FROM v_invoice_balance WHERE invoice_id = @inv;                -- 500 lower (visible to us only so far)
COMMIT;                                                                        -- now permanent for everyone
SELECT * FROM v_invoice_balance WHERE invoice_id = @inv;                      -- balance = original - 500  [SCREENSHOT]

-- 2B  FAILURE -> ROLLBACK : two installments must both succeed; the second one is invalid
START TRANSACTION;
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, 300, NOW(), 'wechat_pay', 'BAQIR-DEMO-B1');  -- works...
SELECT COUNT(*) AS demo_payments_inside_txn FROM payment WHERE reference LIKE 'BAQIR-DEMO%';   -- 2 (A and B1)
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, -50, NOW(), 'wechat_pay', 'BAQIR-DEMO-B2');  -- ERROR 3819 chk_payment_amount
-- Only the failed INSERT was undone. The transaction is still open and B1 is still pending:
SELECT COUNT(*) AS demo_payments_inside_txn FROM payment WHERE reference LIKE 'BAQIR-DEMO%';   -- still 2
ROLLBACK;                                                                      -- undo EVERYTHING since START TRANSACTION
SELECT COUNT(*) AS demo_payments_after_rollback FROM payment WHERE reference LIKE 'BAQIR-DEMO%';  -- 1 (only A)  [SCREENSHOT]

-- 2C  SAVEPOINT: two installments in one transaction; the second one was typed wrongly
START TRANSACTION;
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, 1000, NOW(), 'bank_transfer', 'BAQIR-DEMO-C1');
SAVEPOINT after_first_installment;                                             -- a bookmark inside the transaction
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, 90000, NOW(), 'bank_transfer', 'BAQIR-DEMO-C2');   -- typo: far too much
SELECT balance FROM v_invoice_balance WHERE invoice_id = @inv;                 -- NEGATIVE balance = overpaid (the typo got through!)
ROLLBACK TO SAVEPOINT after_first_installment;                                 -- undo ONLY the second installment
SELECT balance FROM v_invoice_balance WHERE invoice_id = @inv;                 -- original - 500 - 1000 (first installment kept)
INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (@inv, 400, NOW(), 'bank_transfer', 'BAQIR-DEMO-C3');   -- the correct second installment
COMMIT;
SELECT * FROM v_invoice_balance WHERE invoice_id = @inv;                       -- paid = old paid + 500 + 1000 + 400  [SCREENSHOT]

-- 2D  A rule the DATABASE does not enforce by itself: overpayment.
--     Esa's schema only has CHECK (amount > 0) on payment, so the plain INSERT of 2C accepted 90000.
--     Our procedure sp_pay_invoice locks the invoice row, adds up the payments and refuses overpayment:
CALL sp_pay_invoice(@inv, 90000, 'cash', 'BAQIR-DEMO-D', @st, @msg);
SELECT @st AS status, @msg AS message;                                         -- REJECTED: exceeds the open balance  [SCREENSHOT]
CALL sp_pay_invoice(@inv, 100, 'cash', 'BAQIR-DEMO-D', @st, @msg);
SELECT @st AS status, @msg AS message;                                         -- PAID
--     (Suggestion for Esa: a BEFORE INSERT trigger on payment could enforce BR-18 for every client.)

-- 2E  Clean up so the demo can be repeated
DELETE FROM payment WHERE reference LIKE 'BAQIR-DEMO%';

-- =====================================================================
-- ACID: where each letter is demonstrated (copy this table into the report)
-- ---------------------------------------------------------------------------------------------
-- A Atomicity   all-or-nothing        Scenario 2B: the first installment is undone with the failed second
-- C Consistency valid state -> valid  CHECK / FOREIGN KEY / UNIQUE refuse bad data: run the tests below
-- I Isolation   transactions do not   Scenario 1A/1B and sql/10_concurrency.sql (isolation levels)
--               disturb each other
-- D Durability  committed data        Test D below: COMMIT, crash the server, restart, row is still there
--               survives a crash
-- =====================================================================

-- ---- C: Consistency tests (each statement must FAIL; screenshot the error messages) ----
INSERT INTO payment (invoice_id, amount, paid_at, method) VALUES (@inv, -50, NOW(), 'cash');       -- ERROR 3819 chk_payment_amount (BR-17)
INSERT INTO payment (invoice_id, amount, paid_at, method) VALUES (999999, 100, NOW(), 'cash');     -- ERROR 1452 foreign key: invoice does not exist
INSERT INTO payment (invoice_id, amount, paid_at, method) VALUES (@inv, 100, NOW(), 'bitcoin');    -- ERROR 3819 chk_payment_method
INSERT INTO enrollment (student_id, section_id, enrolled_on)
SELECT student_id, section_id, CURDATE() FROM enrollment WHERE enrollment_id = 1;                  -- ERROR 1062 duplicate (student, section), BR-02
UPDATE enrollment SET final_score = 150 WHERE enrollment_id = 1;                                    -- ERROR 3819 chk_enrollment_score (BR-13)
UPDATE enrollment SET status = 'dropped' WHERE enrollment_id = 1;                                   -- ERROR 3819 chk_enrollment_dropped (a scored enrollment cannot be dropped)

-- ---- D: Durability test (needs access to the server process) ----
-- D1  Save a marker row and COMMIT it, then start a second one WITHOUT committing:
--       START TRANSACTION;
--       INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (<invoice id>, 123.45, NOW(), 'cash', 'BAQIR-DEMO-D1');
--       COMMIT;
--       START TRANSACTION;                       -- second marker, deliberately NOT committed
--       INSERT INTO payment (invoice_id, amount, paid_at, method, reference) VALUES (<invoice id>, 999.99, NOW(), 'cash', 'BAQIR-DEMO-D2');
-- D2  Crash the server WITHOUT a clean shutdown.
--       Windows: Task Manager -> Details -> mysqld.exe -> End task      (or: taskkill /F /IM mysqld.exe  in an Administrator cmd)
--       (If MySQL runs as a service, Windows may restart it by itself; that is fine.)
-- D3  Start the MySQL service again (Services -> MySQL80 -> Start, or:  net start MySQL80)
-- D4  Reconnect and check:  SELECT * FROM payment WHERE reference LIKE 'BAQIR-DEMO-D%';
--     -> only 123.45 is there (committed = durable); 999.99 is gone (never committed = rolled back by crash recovery).
--     Why: with innodb_flush_log_at_trx_commit = 1 (default) the redo log is written to disk at COMMIT,
--     and InnoDB replays it during "crash recovery" at startup.   Check it:
SELECT @@innodb_flush_log_at_trx_commit AS flush_at_commit;                  -- 1 = fully durable
-- Remove the markers afterwards:  DELETE FROM payment WHERE reference LIKE 'BAQIR-DEMO-D%';
