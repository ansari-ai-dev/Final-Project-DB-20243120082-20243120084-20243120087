-- ============================================================================
-- 03_indexes.sql  -  secondary indexes (MySQL 8.0, InnoDB)
-- Phase 3. Owner: Esa. Reasons for each index: docs/03_physical_design.md, "Index choices".
--
-- Already indexed by the schema, so NOT repeated here:
--   * every PRIMARY KEY and UNIQUE constraint,
--   * every foreign key column (InnoDB creates a supporting index automatically).
-- These indexes are for the queries and rules we actually run. They are created after the
-- bulk load, which is faster than maintaining them during the load.
-- Run once on a fresh database (run_all.sql does this). Phase 4's 09_index_test.sql
-- drops and re-creates them to measure the difference.
-- ============================================================================
USE smart_campus;

-- Student search by name (FR-01).
CREATE INDEX idx_student_name ON student (name);

-- Seat counting and the last-seat check (BR-03): WHERE section_id = ? AND status = 'active'.
-- Covers the count without reading table rows.
CREATE INDEX idx_enrollment_section_status ON enrollment (section_id, status);

-- Student's own enrollments by status (timetable, credit load BR-10).
CREATE INDEX idx_enrollment_student_status ON enrollment (student_id, status);

-- Teacher clash check and "my sections" (BR-09): WHERE teacher_id = ? AND semester_id = ?.
CREATE INDEX idx_section_teacher_semester ON section (teacher_id, semester_id);

-- Room clash check (BR-08): same room, same weekday, overlapping periods.
CREATE INDEX idx_meeting_room_time ON section_meeting (classroom_id, weekday, start_period, end_period);

-- Overdue-invoice check at enrollment (BR-11) and unpaid-invoice report (FR-14).
CREATE INDEX idx_invoice_due_date ON invoice (due_date);

-- Invoice balance: SUM(amount) per invoice answered from the index alone (BR-18, FR-12).
CREATE INDEX idx_payment_invoice_amount ON payment (invoice_id, amount);

-- Grade history of an enrollment in time order (BR-14).
CREATE INDEX idx_audit_enrollment_time ON grade_audit (enrollment_id, changed_at);
