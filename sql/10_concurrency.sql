-- =====================================================================
-- Phase 5, part 2: ISOLATION LEVELS, LOCKING, DEADLOCK      Owner: Baqir
-- Use TWO Workbench query tabs (Session A, Session B). In BOTH tabs run first:   USE smart_campus;
-- Execute ONE statement at a time (put the cursor on it, press Ctrl+Enter) in the numbered order.
-- Automatic version of every test below:  py -3.11 scripts/concurrency_demo.py dirty | nonrepeatable | phantom | deadlock
-- Demo rows (Esa's seed data): enrollments 8001 and 8002 (Fall 2026, final_score NULL at start),
-- section 370 (capacity 40, 39 taken) and student 2 (eligible, not enrolled in 370).
-- Esa's seed has grade_audit rows 1..398. Our UPDATEs of final_score fire the audit trigger, so the reset
-- below removes only audit rows with audit_id > 398.
-- IMPORTANT: "SET SESSION TRANSACTION ISOLATION LEVEL" applies to the NEXT transactions of that tab only.
-- Workbench tabs have autocommit ON; START TRANSACTION switches it off until COMMIT/ROLLBACK.
-- Reset before each test (either tab):
--     UPDATE enrollment SET final_score = NULL WHERE enrollment_id IN (8001,8002);  DELETE FROM grade_audit WHERE audit_id > 398;
--     DELETE FROM enrollment WHERE student_id = 2 AND section_id = 370;
-- =====================================================================
USE smart_campus;
SELECT @@transaction_isolation AS default_level;         -- REPEATABLE-READ is the InnoDB default [SCREENSHOT]

-- =====================================================================
-- TEST 1: DIRTY READ  (reading data another transaction has NOT committed)
-- =====================================================================
-- 1.1 A:  SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
-- 1.2 A:  START TRANSACTION;
-- 1.3 B:  START TRANSACTION;
-- 1.4 B:  UPDATE enrollment SET final_score = 99 WHERE enrollment_id = 8001;       (do NOT commit)
-- 1.5 A:  SELECT final_score FROM enrollment WHERE enrollment_id = 8001;           -> 99  DIRTY READ  [SCREENSHOT]
-- 1.6 B:  ROLLBACK;                                                       (the 99 never really existed)
-- 1.7 A:  SELECT final_score FROM enrollment WHERE enrollment_id = 8001;           -> NULL (A had used a value that vanished)
-- 1.8 A:  COMMIT;
-- Repeat 1.1-1.8 with   READ COMMITTED   in step 1.1:  step 1.5 now shows NULL = no dirty read [SCREENSHOT]

-- =====================================================================
-- TEST 2: NON-REPEATABLE READ  (same row read twice, different value)
-- =====================================================================
-- 2.1 A:  SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- 2.2 A:  START TRANSACTION;
-- 2.3 A:  SELECT final_score FROM enrollment WHERE enrollment_id = 8001;           -> NULL
-- 2.4 B:  UPDATE enrollment SET final_score = 77 WHERE enrollment_id = 8001;       (autocommit: committed at once)
-- 2.5 A:  SELECT final_score FROM enrollment WHERE enrollment_id = 8001;           -> 77  NON-REPEATABLE READ [SCREENSHOT]
-- 2.6 A:  COMMIT;
-- Reset the score, then repeat with  REPEATABLE READ  in step 2.1:  step 2.5 still shows NULL [SCREENSHOT]
-- (A works on a "snapshot" taken at its first read; after COMMIT A would see 77.)

-- =====================================================================
-- TEST 3: PHANTOM READ  (a NEW row appears in a repeated range query)
-- =====================================================================
-- 3.1 A:  SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- 3.2 A:  START TRANSACTION;
-- 3.3 A:  SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';   -> 39
-- 3.4 B:  INSERT INTO enrollment (student_id, section_id, enrolled_on) VALUES (2, 370, CURDATE());
-- 3.5 A:  SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';   -> 40  PHANTOM [SCREENSHOT]
-- 3.6 A:  COMMIT;                       then reset (DELETE the row of student 2 in section 370)
-- Repeat with REPEATABLE READ: step 3.5 still shows 39 (snapshot), BUT
--     A:  SELECT COUNT(*) ... FOR UPDATE;   -> 40  (a locking read always sees the newest committed rows)
-- Repeat with SERIALIZABLE:
--     3.4 B's INSERT WAITS (A's SELECT took shared locks on the range) and fails after
--     innodb_lock_wait_timeout (50 s; run  SET SESSION innodb_lock_wait_timeout = 5;  in B first) with
--     ERROR 1205 Lock wait timeout exceeded. No phantom is possible. [SCREENSHOT]

-- =====================================================================
-- SUMMARY TABLE for the report (verified with scripts/concurrency_demo.py on MySQL 8.0)
--   Level              Dirty read    Non-repeatable read    Phantom (plain SELECT)
--   READ UNCOMMITTED   possible      possible               possible
--   READ COMMITTED     prevented     possible               possible
--   REPEATABLE READ    prevented     prevented              prevented for plain SELECT (InnoDB snapshot),
--                                                           but visible to FOR UPDATE / UPDATE
--   SERIALIZABLE       prevented     prevented              prevented (writers wait on range locks)
-- =====================================================================

-- =====================================================================
-- TEST 4: LOCKING  (row lock wait, then timeout)
-- =====================================================================
-- 4.1 A:  START TRANSACTION;
-- 4.2 A:  UPDATE enrollment SET final_score = 55 WHERE enrollment_id = 8001;       (A now holds an exclusive row lock)
-- 4.3 B:  SET SESSION innodb_lock_wait_timeout = 10;
-- 4.4 B:  UPDATE enrollment SET final_score = 66 WHERE enrollment_id = 8001;       -> B WAITS ("Running...")  [SCREENSHOT]
-- 4.5 THIRD TAB (while B waits): the lock picture
SELECT object_name, index_name, lock_type, lock_mode, lock_status, thread_id
FROM performance_schema.data_locks WHERE object_name = 'enrollment';
SELECT wait_started, wait_age, locked_table, locked_index, waiting_query, blocking_pid, blocking_query
FROM sys.innodb_lock_waits;                                              -- who waits for whom  [SCREENSHOT]
-- 4.6 Let B time out (ERROR 1205) OR end the wait early:   A: COMMIT;  -> B's UPDATE then completes.
-- A different row is NOT blocked: with A holding row 1, B can UPDATE enrollment_id = 8002 immediately
-- (InnoDB locks single rows, not the whole table).
-- 4.7 Clean up: reset scores (see the reset lines at the top).
-- Table-level lock for contrast (blocks everybody, avoid in real systems):
--     A: LOCK TABLES section READ;   B: UPDATE section SET capacity = capacity WHERE section_id = 1;  -> waits
--     A: UNLOCK TABLES;

-- =====================================================================
-- TEST 5: DEADLOCK  (two transactions each waiting for the other)
-- =====================================================================
-- 5.1 A:  START TRANSACTION;
-- 5.2 A:  UPDATE enrollment SET final_score = 50 WHERE enrollment_id = 8001;       (A locks row 1)
-- 5.3 B:  START TRANSACTION;
-- 5.4 B:  UPDATE enrollment SET final_score = 50 WHERE enrollment_id = 8002;       (B locks row 2)
-- 5.5 A:  UPDATE enrollment SET final_score = 60 WHERE enrollment_id = 8002;       -> A waits for B
-- 5.6 B:  UPDATE enrollment SET final_score = 60 WHERE enrollment_id = 8001;       -> circular wait!
--         InnoDB detects the cycle at once and rolls back ONE transaction (the "victim"):
--         ERROR 1213 (40001): Deadlock found when trying to get lock; try restarting transaction  [SCREENSHOT]
-- 5.7 The survivor's waiting UPDATE now completes:   COMMIT;  in that tab. The victim's tab: ROLLBACK;
-- 5.8 Evidence of what happened (screenshot the "LATEST DETECTED DEADLOCK" section):
SHOW ENGINE INNODB STATUS;           -- in Workbench: click the "Status" cell value -> Open Value in Viewer
-- HOW TO PREVENT DEADLOCKS (write this in the report):
--   * always lock rows in the SAME order in every transaction (e.g. lowest id first);
--     the procedure sp_enroll_student always locks student first, then section;
--   * keep transactions short; * be ready to RETRY a transaction that got error 1213.
-- Clean up:  UPDATE enrollment SET final_score = NULL WHERE enrollment_id IN (8001,8002);  DELETE FROM grade_audit WHERE audit_id > 398;
