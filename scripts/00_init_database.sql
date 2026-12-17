/*
===============================================================================
 00_init_database.sql
 Creates the RetailDW database, the medallion schemas and the audit tables.

 WARNING: drops and recreates RetailDW if it already exists.
===============================================================================
*/
USE master;
GO

IF DB_ID(N'RetailDW') IS NOT NULL
BEGIN
    ALTER DATABASE RetailDW SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE RetailDW;
END;
GO

CREATE DATABASE RetailDW;
GO

USE RetailDW;
GO

CREATE SCHEMA bronze;   -- raw data, loaded as-is from source files
GO
CREATE SCHEMA silver;   -- cleansed, typed, de-duplicated data
GO
CREATE SCHEMA gold;     -- star schema for reporting
GO
CREATE SCHEMA audit;    -- ETL run logging
GO

CREATE TABLE audit.etl_run_log
(
    run_id        INT IDENTITY(1,1) PRIMARY KEY,
    layer         VARCHAR(10)    NOT NULL,
    started_at    DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME(),
    finished_at   DATETIME2(0)   NULL,
    status        VARCHAR(10)    NOT NULL DEFAULT 'Running',
    error_message NVARCHAR(4000) NULL
);
GO

CREATE TABLE audit.etl_step_log
(
    step_id       INT IDENTITY(1,1) PRIMARY KEY,
    run_id        INT          NOT NULL REFERENCES audit.etl_run_log(run_id),
    step_name     VARCHAR(100) NOT NULL,
    rows_affected INT          NULL,
    logged_at     DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE OR ALTER PROCEDURE audit.start_run @layer VARCHAR(10), @run_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT audit.etl_run_log (layer) VALUES (@layer);
    SET @run_id = SCOPE_IDENTITY();
    PRINT CONCAT('=== ', UPPER(@layer), ' load started (run_id ', @run_id, ') ===');
END;
GO

CREATE OR ALTER PROCEDURE audit.log_step @run_id INT, @step_name VARCHAR(100), @rows INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT audit.etl_step_log (run_id, step_name, rows_affected) VALUES (@run_id, @step_name, @rows);
    PRINT CONCAT('  ', LEFT(@step_name + REPLICATE(' ', 35), 35), FORMAT(@rows, 'N0'), ' rows');
END;
GO

CREATE OR ALTER PROCEDURE audit.end_run @run_id INT, @error NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE audit.etl_run_log
       SET finished_at   = SYSDATETIME(),
           status        = CASE WHEN @error IS NULL THEN 'Succeeded' ELSE 'Failed' END,
           error_message = @error
     WHERE run_id = @run_id;

    DECLARE @secs INT = (SELECT DATEDIFF(SECOND, started_at, finished_at) FROM audit.etl_run_log WHERE run_id = @run_id);
    PRINT CONCAT('=== run ', @run_id, CASE WHEN @error IS NULL THEN ' succeeded' ELSE ' FAILED: ' + @error END,
                 ' in ', @secs, 's ===');
END;
GO
