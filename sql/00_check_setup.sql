-- Phase 0: run in MySQL Workbench and screenshot the results
SELECT VERSION() AS server_version;
SELECT @@transaction_isolation AS isolation_level;
SELECT @@log_bin AS binary_log_on;   -- 1 is needed for point-in-time recovery
SHOW VARIABLES LIKE 'secure_file_priv';
