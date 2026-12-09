-- ============================================================================
-- run_all.sql  -  rebuilds the whole database from nothing
-- Run with the mysql command line client, from the sql/ folder (SOURCE does not work in Workbench):
--     cd sql
--     mysql -u root -p --default-character-set=utf8mb4 -e "SOURCE run_all.sql"
-- Test, concurrency and recovery scripts (07, 09, 10, 11, 12) are run by hand, not from here.
-- Order matters: data is loaded before indexes (faster) and before procedures/triggers.
-- ============================================================================
DROP DATABASE IF EXISTS smart_campus;
CREATE DATABASE smart_campus CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE smart_campus;
SOURCE 01_schema.sql;
SOURCE 02_data.sql;
SOURCE 03_indexes.sql;
SOURCE 05_procedures.sql;
SOURCE 06_triggers.sql;
SOURCE 08_security.sql;
