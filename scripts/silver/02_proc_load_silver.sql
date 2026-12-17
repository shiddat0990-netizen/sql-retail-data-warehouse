/*
===============================================================================
 silver.load_silver
 Cleanses Bronze data and loads it into the typed Silver tables.

 Cleansing rules
   customers   : trim text, lower-case e-mail, standardise gender / marital
                 status / country codes, keep only the latest record per id
   products    : trim names, proper-case categories, impute missing cost from
                 the average cost ratio of the same subcategory
   orders      : parse mixed date formats, drop ship dates earlier than the
                 order date
   order_items : fix negative quantities, fill missing prices from the list
                 price, keep only lines that belong to a valid order/product

 Example:
     EXEC silver.load_silver;
===============================================================================
*/
USE RetailDW;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @run_id INT, @rows INT;

    EXEC audit.start_run @layer = 'silver', @run_id = @run_id OUTPUT;

    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM silver.order_items;
        DELETE FROM silver.orders;
        DELETE FROM silver.products;
        DELETE FROM silver.customers;

        /* ---------------- customers ---------------- */
        WITH cleaned AS
        (
            SELECT
                c.id                                   AS customer_id,
                TRIM(b.first_name)                     AS first_name,
                TRIM(b.last_name)                      AS last_name,
                NULLIF(LOWER(TRIM(b.email)), N'')      AS email,
                CASE UPPER(TRIM(b.gender))
                    WHEN N'M' THEN N'Male'   WHEN N'MALE'   THEN N'Male'
                    WHEN N'F' THEN N'Female' WHEN N'FEMALE' THEN N'Female'
                    ELSE N'Unknown' END                AS gender,
                CASE UPPER(TRIM(b.marital_status))
                    WHEN N'S' THEN N'Single'  WHEN N'SINGLE'  THEN N'Single'
                    WHEN N'M' THEN N'Married' WHEN N'MARRIED' THEN N'Married'
                    ELSE N'Unknown' END                AS marital_status,
                CASE UPPER(TRIM(b.country))
                    WHEN N'UZ' THEN N'Uzbekistan' WHEN N'UZBEKISTAN' THEN N'Uzbekistan'
                    WHEN N'DE' THEN N'Germany'
                    WHEN N'UK' THEN N'United Kingdom'
                    WHEN N''   THEN N'Unknown'
                    ELSE TRIM(b.country) END           AS country,
                c.created_at,
                ROW_NUMBER() OVER (PARTITION BY c.id ORDER BY c.created_at DESC) AS rn
            FROM bronze.customers AS b
            CROSS APPLY (SELECT TRY_CAST(b.customer_id AS INT)       AS id,
                                silver.fn_parse_date(b.created_at)  AS created_at) AS c
            WHERE c.id IS NOT NULL
        )
        INSERT silver.customers (customer_id, first_name, last_name, email, gender, marital_status, country, created_at)
        SELECT customer_id, first_name, last_name, email, gender, marital_status, country, created_at
        FROM cleaned
        WHERE rn = 1;
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'customers', @rows;

        /* ---------------- products ---------------- */
        WITH typed AS
        (
            SELECT
                TRY_CAST(product_id AS INT)                                   AS product_id,
                TRIM(product_name)                                            AS product_name,
                UPPER(LEFT(TRIM(category), 1)) + LOWER(SUBSTRING(TRIM(category), 2, 50)) AS category,
                TRIM(subcategory)                                             AS subcategory,
                TRY_CAST(NULLIF(TRIM(unit_cost), N'') AS DECIMAL(10, 2))      AS unit_cost,
                TRY_CAST(list_price AS DECIMAL(10, 2))                        AS list_price,
                silver.fn_parse_date(launched_at)                             AS launched_at
            FROM bronze.products
        )
        INSERT silver.products (product_id, product_name, category, subcategory, unit_cost, list_price, cost_is_estimated, launched_at)
        SELECT
            product_id, product_name, category, subcategory,
            COALESCE(unit_cost,
                     ROUND(list_price * AVG(unit_cost / list_price) OVER (PARTITION BY subcategory), 2)),
            list_price,
            CASE WHEN unit_cost IS NULL THEN 1 ELSE 0 END,
            launched_at
        FROM typed
        WHERE product_id IS NOT NULL AND list_price IS NOT NULL;
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'products', @rows;

        /* ---------------- orders ---------------- */
        INSERT silver.orders (order_id, customer_id, order_date, ship_date, status, channel)
        SELECT
            o.id,
            TRY_CAST(b.customer_id AS INT),
            o.order_date,
            CASE WHEN o.ship_date >= o.order_date THEN o.ship_date END,   -- invalid -> NULL
            TRIM(b.status),
            TRIM(b.channel)
        FROM bronze.orders AS b
        CROSS APPLY (SELECT TRY_CAST(b.order_id AS INT)       AS id,
                            silver.fn_parse_date(b.order_date) AS order_date,
                            silver.fn_parse_date(b.ship_date)  AS ship_date) AS o
        WHERE o.id IS NOT NULL
          AND o.order_date IS NOT NULL
          AND TRY_CAST(b.customer_id AS INT) IS NOT NULL;
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'orders', @rows;

        /* ---------------- order_items ---------------- */
        INSERT silver.order_items (order_id, line_no, product_id, quantity, unit_price, discount)
        SELECT
            o.order_id,
            TRY_CAST(b.line_no AS INT),
            p.product_id,
            ABS(TRY_CAST(b.quantity AS INT)),                                     -- sign errors
            COALESCE(TRY_CAST(NULLIF(TRIM(b.unit_price), N'') AS DECIMAL(10, 2)), p.list_price),
            COALESCE(TRY_CAST(b.discount AS DECIMAL(4, 2)), 0)
        FROM bronze.order_items AS b
        JOIN silver.orders   AS o ON o.order_id   = TRY_CAST(b.order_id AS INT)
        JOIN silver.products AS p ON p.product_id = TRY_CAST(b.product_id AS INT)
        WHERE TRY_CAST(b.line_no AS INT) IS NOT NULL
          AND COALESCE(TRY_CAST(b.quantity AS INT), 0) <> 0;
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'order_items', @rows;

        COMMIT TRANSACTION;
        EXEC audit.end_run @run_id;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        DECLARE @err NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC audit.end_run @run_id, @err;
        THROW;
    END CATCH;
END;
GO
