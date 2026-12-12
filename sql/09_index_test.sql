-- =====================================================================
-- Index comparison with EXPLAIN ANALYZE            Phase 4. Owner: Baqir
-- PART A  Esa's REAL indexes (sql/03_indexes.sql) on his REAL tables (14,224 enrollments,
--         193k attendance rows, 3,050 payments): measured with MySQL 8 INVISIBLE indexes.
--         Why not DROP INDEX? Several of Esa's indexes are also the index that a FOREIGN KEY needs
--         (e.g. idx_enrollment_section_status for fk_enrollment_section): MySQL refuses to drop them
--         (ERROR 1553). An INVISIBLE index still exists and is still maintained, but the optimizer
--         ignores it, so "invisible" = "before", "visible" = "after". Instant and fully reversible.
-- PART B  A separate 300,000-row table (perf_enrollment), because 50-14,000 rows are too small for big
--         differences: we build it, measure queries before/after an index, 3 runs each.
-- Run by hand in Workbench or:  mysql -u root -p smart_campus < 09_index_test.sql
-- (For a median timing table of Part B use:  py -3.11 scripts/bench_index.py)
-- Screenshots: screenshots/phase4_queries/30_A1_before.png, 31_A1_after.png ...
-- =====================================================================
USE smart_campus;

-- ---------------------------------------------------------------------
-- HOW TO READ EXPLAIN ANALYZE
--   "Table scan" = every row is read (slow).  "Index lookup / range scan" = the index is used (fast).
--   "Covering index lookup" = even the table rows are not needed: the answer comes from the index alone.
--   "actual time=A..B rows=R loops=L": A = time to first row, B = time to the last row, in milliseconds.
--   Run each query 3 times; report the median. The first run can be slower (cold cache).
-- ---------------------------------------------------------------------

-- ======================= PART A: Esa's real indexes ==========================
ANALYZE TABLE student, enrollment, payment, attendance;       -- fresh statistics

-- ---------------------------------------------------------------------
-- A1  Seat count of one section (BR-03, used on EVERY enrollment)     index: idx_enrollment_section_status
-- ---------------------------------------------------------------------
ALTER TABLE enrollment ALTER INDEX idx_enrollment_section_status INVISIBLE;     -- BEFORE
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';
ALTER TABLE enrollment ALTER INDEX idx_enrollment_section_status VISIBLE;       -- AFTER
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';
EXPLAIN ANALYZE SELECT COUNT(*) FROM enrollment WHERE section_id = 370 AND status = 'active';

-- ---------------------------------------------------------------------
-- A2  Balance of one invoice (BR-18)                                  index: idx_payment_invoice_amount
-- ---------------------------------------------------------------------
ALTER TABLE payment ALTER INDEX idx_payment_invoice_amount INVISIBLE;           -- BEFORE
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;
ALTER TABLE payment ALTER INDEX idx_payment_invoice_amount VISIBLE;             -- AFTER
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;
EXPLAIN ANALYZE SELECT SUM(amount) FROM payment WHERE invoice_id = 1601;

-- ---------------------------------------------------------------------
-- A3  Student search by name prefix (FR-01)                           index: idx_student_name
--     Only 1,000 students: the gain is real but tiny in absolute terms.
-- ---------------------------------------------------------------------
ALTER TABLE student ALTER INDEX idx_student_name INVISIBLE;                     -- BEFORE
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
ALTER TABLE student ALTER INDEX idx_student_name VISIBLE;                       -- AFTER
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE 'Tariq%';
-- Same index, but the search is "contains" instead of "starts with": a leading % cannot use any B-tree index.
EXPLAIN ANALYZE SELECT * FROM student WHERE name LIKE '%Khan';                  -- table scan even with the index

-- ---------------------------------------------------------------------
-- A4  NO GAIN on real data: idx_enrollment_student_status
--     The UNIQUE key uq_enrollment_student_section (student_id, section_id) already starts with student_id,
--     so "all enrollments of one student" is fast with or without the extra index.
-- ---------------------------------------------------------------------
ALTER TABLE enrollment ALTER INDEX idx_enrollment_student_status INVISIBLE;     -- BEFORE
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
ALTER TABLE enrollment ALTER INDEX idx_enrollment_student_status VISIBLE;       -- AFTER
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
EXPLAIN ANALYZE SELECT * FROM enrollment WHERE student_id = 1 AND status = 'active';
-- Report honestly: no measurable gain here; the index mainly helps when the query also needs the
-- status column ("covering"), or when status filtering removes most rows. Discuss with Esa whether to keep it.

-- ---------------------------------------------------------------------
-- A5  A MISSING index on the biggest table (193k attendance rows)     proposed: idx_attendance_section_mark
--     Query behind Q9 "attendance rate per section". attendance has no index starting with section_id
--     (its PRIMARY KEY starts with enrollment_id), so the whole table is scanned.
-- ---------------------------------------------------------------------
-- BEFORE
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
-- AFTER (test index; not part of Esa's 03_indexes.sql: suggest it to him if the gain is clear)
CREATE INDEX idx_attendance_section_mark ON attendance (section_id, mark);
ANALYZE TABLE attendance;
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
EXPLAIN ANALYZE SELECT mark, COUNT(*) FROM attendance WHERE section_id = 201 GROUP BY mark;
-- Cost of this index: disk space and slower INSERTs into attendance
SELECT index_name, ROUND(stat_value * @@innodb_page_size / 1024 / 1024, 2) AS size_mb
FROM mysql.innodb_index_stats
WHERE database_name = DATABASE() AND table_name = 'attendance' AND stat_name = 'size';
DROP INDEX idx_attendance_section_mark ON attendance;     -- leave Esa's schema exactly as it was

-- All of Esa's indexes are visible again (check):
SELECT table_name, index_name, is_visible FROM information_schema.statistics
WHERE table_schema = DATABASE() AND index_name LIKE 'idx\_%' AND is_visible = 'NO';     -- must return 0 rows

-- ======================= PART B: 300,000-row table ===========================
-- ---------------------------------------------------------------------
-- B0: build the big table (no secondary indexes yet, only the PRIMARY KEY)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS perf_enrollment;
CREATE TABLE perf_enrollment (
    perf_id     INT UNSIGNED NOT NULL PRIMARY KEY,
    student_id  INT UNSIGNED NOT NULL,                  -- 1..50000   (high cardinality)
    section_id  INT UNSIGNED NOT NULL,                  -- 1..2000
    status      ENUM('enrolled','dropped','waitlist') NOT NULL,   -- only 3 values (low cardinality)
    grade       DECIMAL(5,2) NULL,
    enrolled_at DATETIME NOT NULL
) ENGINE=InnoDB;

SET SESSION cte_max_recursion_depth = 400000;

INSERT INTO perf_enrollment
WITH RECURSIVE n AS (SELECT 1 AS i UNION ALL SELECT i + 1 FROM n WHERE i < 300000)
SELECT i,
       1 + (i * 7919)   MOD 50000,
       1 + (i * 104729) MOD 2000,
       ELT(1 + i MOD 3, 'enrolled', 'dropped', 'waitlist'),
       (i * 37) MOD 101,
       DATE_ADD('2025-01-01 08:00:00', INTERVAL (i MOD 700) DAY)
FROM n;

ANALYZE TABLE perf_enrollment;         -- refresh statistics so the optimizer plans correctly
SELECT COUNT(*) AS rows_in_perf_table FROM perf_enrollment;

-- Remove old test indexes if you run this file twice
DROP PROCEDURE IF EXISTS _drop_perf_indexes;
DELIMITER $$
CREATE PROCEDURE _drop_perf_indexes()
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics WHERE table_schema = DATABASE()
               AND table_name = 'perf_enrollment' AND index_name = 'idx_perf_student') THEN
        DROP INDEX idx_perf_student ON perf_enrollment; END IF;
    IF EXISTS (SELECT 1 FROM information_schema.statistics WHERE table_schema = DATABASE()
               AND table_name = 'perf_enrollment' AND index_name = 'idx_perf_date') THEN
        DROP INDEX idx_perf_date ON perf_enrollment; END IF;
    IF EXISTS (SELECT 1 FROM information_schema.statistics WHERE table_schema = DATABASE()
               AND table_name = 'perf_enrollment' AND index_name = 'idx_perf_section_status') THEN
        DROP INDEX idx_perf_section_status ON perf_enrollment; END IF;
    IF EXISTS (SELECT 1 FROM information_schema.statistics WHERE table_schema = DATABASE()
               AND table_name = 'perf_enrollment' AND index_name = 'idx_perf_status') THEN
        DROP INDEX idx_perf_status ON perf_enrollment; END IF;
END$$
DELIMITER ;
CALL _drop_perf_indexes();
DROP PROCEDURE _drop_perf_indexes;

-- ---------------------------------------------------------------------
-- B-T1  Point lookup: all rows of ONE student            (expect big gain)
-- ---------------------------------------------------------------------
-- BEFORE (no index on student_id): full scan of 300,000 rows
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;

CREATE INDEX idx_perf_student ON perf_enrollment (student_id);
ANALYZE TABLE perf_enrollment;

-- AFTER
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE student_id = 12345;

-- ---------------------------------------------------------------------
-- B-T2  Range query: enrollments in one month            (expect gain; only a small slice is read)
-- ---------------------------------------------------------------------
-- BEFORE
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';

CREATE INDEX idx_perf_date ON perf_enrollment (enrolled_at);
ANALYZE TABLE perf_enrollment;

-- AFTER
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment
WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-03-08';

-- ---------------------------------------------------------------------
-- B-T3  Composite index: one section, only 'enrolled' rows, ordered by grade
--     Compare: (a) no index, (b) single-column index on section_id, (c) composite (section_id, status)
-- ---------------------------------------------------------------------
-- (a) BEFORE: no index on section_id
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';

-- (c) AFTER: composite index. Column order matters: equality columns first.
CREATE INDEX idx_perf_section_status ON perf_enrollment (section_id, status);
ANALYZE TABLE perf_enrollment;
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';
EXPLAIN ANALYZE SELECT * FROM perf_enrollment WHERE section_id = 777 AND status = 'enrolled';

-- ---------------------------------------------------------------------
-- B-T4  NO GAIN case (a good report shows this honestly)
--     'status' has only 3 values, so ~33% of the table matches. Reading a third of the table
--     through an index (one random lookup per row) is SLOWER than a plain scan, so MySQL
--     ignores the index or gains nothing.
-- ---------------------------------------------------------------------
-- BEFORE
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';

CREATE INDEX idx_perf_status ON perf_enrollment (status);
ANALYZE TABLE perf_enrollment;

-- AFTER (compare time and the "key" the optimizer chose)
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';
EXPLAIN ANALYZE SELECT COUNT(*), AVG(grade) FROM perf_enrollment WHERE status = 'dropped';

-- ---------------------------------------------------------------------
-- B-T5  NO GAIN case 2: a function around the column hides it from the index
--     (idx_perf_date exists, but YEAR(enrolled_at) cannot use it -> full scan)
-- ---------------------------------------------------------------------
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment WHERE YEAR(enrolled_at) = 2025 AND MONTH(enrolled_at) = 3;
-- Same question written so the index CAN be used (a range on the bare column):
EXPLAIN ANALYZE SELECT COUNT(*) FROM perf_enrollment WHERE enrolled_at >= '2025-03-01' AND enrolled_at < '2025-04-01';

-- ---------------------------------------------------------------------
-- B-last: cost of indexes (every index slows INSERT/UPDATE and uses disk)
-- ---------------------------------------------------------------------
SELECT index_name, ROUND(stat_value * @@innodb_page_size / 1024 / 1024, 2) AS size_mb
FROM mysql.innodb_index_stats
WHERE database_name = DATABASE() AND table_name = 'perf_enrollment' AND stat_name = 'size';

-- When finished you may drop the test table:   DROP TABLE perf_enrollment;
