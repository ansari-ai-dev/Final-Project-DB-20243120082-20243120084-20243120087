-- =====================================================================
-- Trigger: trg_enrollment_score_audit               Phase 4. Owner: Baqir
-- Whenever enrollment.final_score changes, write who/when/old/new into grade_audit (BR-14).
-- Nobody can "quietly" change a grade: the log is written by the database itself.
--   AFTER UPDATE  : runs only after the change succeeded (and is rolled back together with it).
--   "<=>"         : NULL-safe equality, so NULL -> 80 counts as a change, NULL -> NULL does not.
--   USER()        : the account + host that connected (e.g. 'registrar_app@localhost'), which is
--                   what Esa's grade_audit.changed_by column is designed to hold (VARCHAR(288)).
--   changed_at    : filled by the column default CURRENT_TIMESTAMP.
-- =====================================================================
USE smart_campus;

DROP TRIGGER IF EXISTS trg_enrollment_score_audit;

DELIMITER $$

CREATE TRIGGER trg_enrollment_score_audit
AFTER UPDATE ON enrollment
FOR EACH ROW
BEGIN
    IF NOT (OLD.final_score <=> NEW.final_score) THEN
        INSERT INTO grade_audit (enrollment_id, old_score, new_score, changed_by)
        VALUES (NEW.enrollment_id, OLD.final_score, NEW.final_score, USER());
    END IF;
END$$

DELIMITER ;
