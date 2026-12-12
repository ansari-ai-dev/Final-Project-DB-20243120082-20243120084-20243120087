-- =====================================================================
-- !!  DO NOT RUN THIS WHOLE FILE AT ONCE (no lightning bolt, no 'mysql < 11_recovery.sql').  !!
-- !!  STEP 4 deliberately deletes ALL payments (the 'mistake'); you must do the steps one by one,  !!
-- !!  in order, with the [CMD] steps in between.  Running it blindly leaves payment EMPTY.         !!
-- =====================================================================
-- Phase 5, part 3: BACKUP, RESTORE and POINT-IN-TIME RECOVERY (PITR)       Owner: Baqir
-- This file mixes two kinds of steps:
--   [WB]  = SQL, run in MySQL Workbench (a query tab)
--   [CMD] = a command typed in Windows "Command Prompt" (cmd.exe, NOT PowerShell: PowerShell breaks the
--           "<" and "|" characters we need and can change file encoding). Open it as Administrator,
--           because the binary logs live in C:\ProgramData, which normal users may not read.
-- Rehearsed end-to-end on MySQL 8.0 (Linux) with Esa's real data (smart_campus, 16 tables): backup ->
-- good work -> mistake -> restore -> PITR. The same flags apply on Windows.
-- Folder for backups (it is in .gitignore, so dumps are never pushed to GitHub):
--     cd  <your clone>\Final-Project-DB-20243120082-20243120084-20243120087
--     mkdir backups
-- Shortcut for the commands (adjust the version folder to yours, e.g. "MySQL Server 8.0"):
--     set PATH=%PATH%;C:\Program Files\MySQL\MySQL Server 8.0\bin
-- Take a screenshot after every step marked [SCREENSHOT]  ->  screenshots/phase5_transactions/4x_...png
-- IMPORTANT: this demo restores the WHOLE database smart_campus from the backup. Do it on your own laptop
-- and run it BEFORE you add any other data you care about.
-- =====================================================================

-- ---------------------------------------------------------------------
-- STEP 1 [WB]  Is the binary log ON, and where is it?   (PITR needs log_bin = 1)
-- ---------------------------------------------------------------------
SHOW VARIABLES LIKE 'log_bin';              -- ON
SHOW VARIABLES LIKE 'datadir';              -- folder holding binlog.000001, binlog.000002 ...  (write it down)
SHOW VARIABLES LIKE 'binlog_format';        -- ROW (default in 8.0)
SHOW BINARY LOGS;                           -- list of log files with sizes [SCREENSHOT]

USE smart_campus;
-- Starting numbers (with Esa's seed data: 3050 payments, 398 audit rows). Write YOUR numbers down.
SELECT (SELECT COUNT(*) FROM payment)      AS payments_before_backup,
       (SELECT SUM(amount) FROM payment)   AS total_before_backup,
       (SELECT COUNT(*) FROM grade_audit)  AS audit_rows_before_backup,
       (SELECT final_score FROM enrollment WHERE enrollment_id = 8001) AS score_8001;   -- 3050 | 27645438.00 | 398 | NULL  [SCREENSHOT]

-- ---------------------------------------------------------------------
-- STEP 2 [CMD]  FULL BACKUP with mysqldump  (a text file of CREATE/INSERT statements)
-- ---------------------------------------------------------------------
--   mysqldump -u root -p --single-transaction --routines --triggers --events --flush-logs --source-data=2 --databases smart_campus --result-file=backups\full_backup.sql
--
--   --single-transaction  consistent snapshot WITHOUT locking the tables (works for InnoDB)
--   --routines --triggers --events  include sp_enroll_student, sp_pay_invoice, the audit trigger ...
--                         (NOT dumped by default!)
--   --flush-logs          start a NEW binary log file right now, so "everything after the backup" is in new files
--   --source-data=2       write the exact binary-log file + position of the backup as a comment line
--                         (on MySQL older than 8.0.26 use  --master-data=2  instead)
--   --databases           adds CREATE DATABASE / USE lines, so the file restores into an empty server
--   --result-file         the output file (use this instead of ">" which can break the encoding on Windows)
-- The file is about 23 MB with Esa's data. Open backups\full_backup.sql in a text editor (VS Code can open it)
-- and search for "CHANGE MASTER" (or CHANGE REPLICATION SOURCE):
--     -- CHANGE MASTER TO MASTER_LOG_FILE='binlog.000008', MASTER_LOG_POS=157;
-- WRITE DOWN these two values: file = binlog.000008, position = 157.  They are the START of PITR.   [SCREENSHOT]

-- ---------------------------------------------------------------------
-- STEP 3 [WB]  NORMAL, CORRECT WORK after the backup (this must survive the recovery)
--              a payment AND a score change (the score change also fires our audit trigger)
-- ---------------------------------------------------------------------
INSERT INTO payment (invoice_id, amount, paid_at, method, reference)
VALUES (1601, 100, NOW(), 'cash', 'BAQIR-DEMO-REC');
UPDATE enrollment SET final_score = 88 WHERE enrollment_id = 8001;
SELECT NOW() AS good_work_done_at;                                           -- write the time down
SELECT (SELECT COUNT(*) FROM payment)     AS payments,
       (SELECT COUNT(*) FROM grade_audit) AS audit_rows,
       (SELECT final_score FROM enrollment WHERE enrollment_id = 8001) AS score_8001;   -- 3051 | 399 | 88.00  [SCREENSHOT]

-- ---------------------------------------------------------------------
-- STEP 4 [WB]  THE MISTAKE: someone forgets the WHERE clause
-- ---------------------------------------------------------------------
SELECT NOW() AS mistake_at;                                                  -- write the time down
DELETE FROM payment;                                                         -- ALL payments are gone!
SELECT COUNT(*) AS payments_after_mistake FROM payment;                      -- 0  [SCREENSHOT]
-- (Why not just ROLLBACK? Workbench autocommit is ON, so the DELETE is already committed.)

-- ---------------------------------------------------------------------
-- STEP 5 [CMD]  FIND the mistake in the binary log (the "tape recorder" of every change)
-- ---------------------------------------------------------------------
--   mysqlbinlog --base64-output=decode-rows -vv "C:\ProgramData\MySQL\MySQL Server 8.0\Data\binlog.000008" --result-file=backups\binlog8.txt
--   (use the file name from STEP 2; the Data folder is the "datadir" from STEP 1)
-- Open backups\binlog8.txt in VS Code, press Ctrl+F, search:  DELETE FROM `smart_campus`.`payment`
-- A big DELETE is split into several "Delete_rows" events. From the FIRST hit, scroll UP to the nearest line
-- that says  BEGIN . The block looks like this:
--     # at 1107
--     #261211  4:29:51 server id 1  end_log_pos 1185 ... Query  thread_id=... exec_time=0 error_code=0
--     BEGIN
-- The number after "# at" just above that BEGIN (here 1107) is where the mistaken transaction STARTS.
-- We will stop the replay just BEFORE it.                                                           [SCREENSHOT]
-- (Do NOT use a "# at" number from the middle of the DELETE: mysqlbinlog would warn that a statement is partial.)

-- ---------------------------------------------------------------------
-- STEP 6 [CMD]  RESTORE the full backup (state at STEP 2 only)
-- ---------------------------------------------------------------------
--   mysql -u root -p --init-command="SET SESSION sql_log_bin=0" < backups\full_backup.sql
--   (sql_log_bin=0: the restore itself is not written to the binary log, so the log stays clean.)
-- Check in [WB]:
SELECT (SELECT COUNT(*) FROM payment)     AS payments_after_restore,
       (SELECT COUNT(*) FROM grade_audit) AS audit_rows_after_restore,
       (SELECT final_score FROM enrollment WHERE enrollment_id = 8001) AS score_8001;   -- 3050 | 398 | NULL: the good work of STEP 3 is MISSING  [SCREENSHOT]
-- Lesson: a backup alone loses everything done between the backup and the accident.

-- ---------------------------------------------------------------------
-- STEP 7 [CMD]  POINT-IN-TIME RECOVERY: replay the binary log from the backup position up to just before the mistake
-- ---------------------------------------------------------------------
--   mysqlbinlog --start-position=157 --stop-position=1107 "C:\ProgramData\MySQL\MySQL Server 8.0\Data\binlog.000008" | mysql -u root -p
--              ^ position from STEP 2                ^ "# at" number above BEGIN, STEP 5       ^ file from STEP 2
-- Alternative by clock time (precision is one second, so use the position when you can):
--   mysqlbinlog --start-position=157 --stop-datetime="2026-12-11 04:29:51" "...\binlog.000008" | mysql -u root -p
--   (use the time of the mistake from STEP 4: events AT that second are not replayed)
-- If your work after the backup spans several log files, list them in order after the options: file1 file2 ...
-- Check in [WB]:
SELECT (SELECT COUNT(*) FROM payment)     AS payments_after_pitr,
       (SELECT COUNT(*) FROM grade_audit) AS audit_rows_after_pitr,
       (SELECT final_score FROM enrollment WHERE enrollment_id = 8001) AS score_8001;   -- 3051 | 399 | 88.00: good work BACK  [SCREENSHOT]
-- ...including the audit row written by the trigger, and the mistaken DELETE was NOT replayed. Recovery complete.

-- ---------------------------------------------------------------------
-- STEP 8 [WB]  Verify the objects came back with the backup, then clean up
-- ---------------------------------------------------------------------
SHOW PROCEDURE STATUS WHERE Db = 'smart_campus';             -- sp_enroll_student, sp_pay_invoice
SHOW TRIGGERS FROM smart_campus;                              -- trg_enrollment_score_audit
DELETE FROM payment WHERE reference = 'BAQIR-DEMO-REC';
UPDATE enrollment SET final_score = NULL WHERE enrollment_id = 8001;
DELETE FROM grade_audit WHERE audit_id > 398;                 -- back to Esa's 398 seed rows
SELECT COUNT(*) AS payments, (SELECT COUNT(*) FROM grade_audit) AS audit_rows FROM payment;   -- 3050 | 398

-- ---------------------------------------------------------------------
-- TROUBLESHOOTING
--  * "mysqldump is not recognised": use the full path in quotes or the  set PATH=...  line at the top.
--  * "Access denied" reading the binlog: open cmd as Administrator, or copy the binlog file to backups\ first.
--  * mysqlbinlog "unknown variable default-character-set": add  --no-defaults  as the FIRST option.
--  * Replay error "Duplicate entry": you replayed on top of data that was not restored first. Redo STEP 6, then STEP 7.
--  * Warning "range of printed events ends with a row event ... STMT_END_F": your --stop-position was inside a
--    statement. Use the "# at" number above the BEGIN line (STEP 5).
--  * Positions like 157 and 1107 and the times differ on every computer: write down YOUR values.
-- ---------------------------------------------------------------------
