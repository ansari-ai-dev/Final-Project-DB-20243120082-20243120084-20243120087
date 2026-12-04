-- Rebuilds the database. Use the mysql command line client from this folder
-- (SOURCE does not work inside Workbench):   mysql -u root -p   then   SOURCE run_all.sql;
-- Test, concurrency and recovery scripts are run by hand, not from here.
DROP DATABASE IF EXISTS smart_campus;
CREATE DATABASE smart_campus CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE smart_campus;
SOURCE 01_schema.sql;
SOURCE 05_procedures.sql;
SOURCE 06_triggers.sql;
SOURCE 02_data.sql;
SOURCE 03_indexes.sql;
SOURCE 08_security.sql;
