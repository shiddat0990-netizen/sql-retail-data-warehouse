/*
===============================================================================
 bronze.load_bronze
 Full load of the raw CSV files into the Bronze tables with BULK INSERT.

 @data_path : folder that holds the CSV files, as seen by the SQL Server
              service account (e.g. 'C:\RetailDW\raw').

 Example:
     EXEC bronze.load_bronze @data_path = N'C:\RetailDW\raw';
===============================================================================
*/
USE RetailDW;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @data_path NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @run_id INT, @sql NVARCHAR(MAX), @rows INT,
            @table SYSNAME, @file NVARCHAR(100), @i INT = 1;

    DECLARE @sources TABLE (id INT IDENTITY(1,1), table_name SYSNAME, file_name NVARCHAR(100));
    INSERT @sources (table_name, file_name)
    VALUES (N'customers',   N'customers.csv'),
           (N'products',    N'products.csv'),
           (N'orders',      N'orders.csv'),
           (N'order_items', N'order_items.csv');

    EXEC audit.start_run @layer = 'bronze', @run_id = @run_id OUTPUT;

    BEGIN TRY
        WHILE @i <= (SELECT MAX(id) FROM @sources)
        BEGIN
            SELECT @table = table_name, @file = file_name FROM @sources WHERE id = @i;

            SET @sql = N'TRUNCATE TABLE bronze.' + QUOTENAME(@table) + N';
                BULK INSERT bronze.' + QUOTENAME(@table) + N'
                FROM ''' + REPLACE(@data_path + N'\' + @file, N'''', N'''''') + N'''
                WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDQUOTE = ''"'',
                      CODEPAGE = ''65001'', TABLOCK);
                SET @rows = @@ROWCOUNT;';

            EXEC sp_executesql @sql, N'@rows INT OUTPUT', @rows = @rows OUTPUT;
            EXEC audit.log_step @run_id, @table, @rows;

            SET @i += 1;
        END;

        EXEC audit.end_run @run_id;
    END TRY
    BEGIN CATCH
        DECLARE @err NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC audit.end_run @run_id, @err;
        THROW;
    END CATCH;
END;
GO
