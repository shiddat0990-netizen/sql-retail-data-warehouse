/*
===============================================================================
 gold.load_gold
 Loads the star schema from Silver.
   - dimensions: MERGE (SCD Type 1), so surrogate keys stay stable across runs
   - fact:       full refresh; unmatched keys go to the -1 "unknown" member

 Example:
     EXEC gold.load_gold;
===============================================================================
*/
USE RetailDW;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @run_id INT, @rows INT;

    EXEC audit.start_run @layer = 'gold', @run_id = @run_id OUTPUT;

    BEGIN TRY
        BEGIN TRANSACTION;

        /* ---------------- dim_customer (SCD 1) ---------------- */
        MERGE gold.dim_customer AS tgt
        USING
        (
            SELECT customer_id, CONCAT(first_name, N' ', last_name) AS full_name,
                   email, gender, marital_status, country, created_at
            FROM silver.customers
        ) AS src
            ON tgt.customer_id = src.customer_id
        WHEN MATCHED AND EXISTS
        (
            SELECT src.full_name, src.email, src.gender, src.marital_status, src.country, src.created_at
            EXCEPT
            SELECT tgt.full_name, tgt.email, tgt.gender, tgt.marital_status, tgt.country, tgt.created_at
        )
            THEN UPDATE SET full_name = src.full_name, email = src.email, gender = src.gender,
                            marital_status = src.marital_status, country = src.country,
                            created_at = src.created_at, dwh_updated_at = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET
            THEN INSERT (customer_id, full_name, email, gender, marital_status, country, created_at)
                 VALUES (src.customer_id, src.full_name, src.email, src.gender, src.marital_status,
                         src.country, src.created_at);
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'dim_customer (inserted/updated)', @rows;

        /* ---------------- dim_product (SCD 1) ---------------- */
        MERGE gold.dim_product AS tgt
        USING silver.products AS src
            ON tgt.product_id = src.product_id
        WHEN MATCHED AND EXISTS
        (
            SELECT src.product_name, src.category, src.subcategory, src.unit_cost, src.list_price,
                   src.cost_is_estimated, src.launched_at
            EXCEPT
            SELECT tgt.product_name, tgt.category, tgt.subcategory, tgt.unit_cost, tgt.list_price,
                   tgt.cost_is_estimated, tgt.launched_at
        )
            THEN UPDATE SET product_name = src.product_name, category = src.category,
                            subcategory = src.subcategory, unit_cost = src.unit_cost,
                            list_price = src.list_price, cost_is_estimated = src.cost_is_estimated,
                            launched_at = src.launched_at, dwh_updated_at = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET
            THEN INSERT (product_id, product_name, category, subcategory, unit_cost, list_price,
                         cost_is_estimated, launched_at)
                 VALUES (src.product_id, src.product_name, src.category, src.subcategory, src.unit_cost,
                         src.list_price, src.cost_is_estimated, src.launched_at);
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'dim_product (inserted/updated)', @rows;

        /* ---------------- fact_sales (full refresh) ---------------- */
        TRUNCATE TABLE gold.fact_sales;

        INSERT gold.fact_sales
        (
            order_id, line_no, order_date_key, ship_date_key, customer_key, product_key,
            channel, order_status, quantity, unit_price, discount_pct,
            gross_amount, discount_amount, net_amount, cost_amount, profit_amount
        )
        SELECT
            i.order_id,
            i.line_no,
            CONVERT(INT, FORMAT(o.order_date, 'yyyyMMdd')),
            CONVERT(INT, FORMAT(o.ship_date,  'yyyyMMdd')),
            COALESCE(c.customer_key, -1),
            COALESCE(p.product_key,  -1),
            o.channel,
            o.status,
            i.quantity,
            i.unit_price,
            i.discount,
            m.gross,
            m.disc,
            m.gross - m.disc,
            m.cost,
            m.gross - m.disc - m.cost
        FROM silver.order_items AS i
        JOIN silver.orders      AS o ON o.order_id    = i.order_id
        LEFT JOIN gold.dim_customer AS c ON c.customer_id = o.customer_id
        LEFT JOIN gold.dim_product  AS p ON p.product_id  = i.product_id
        CROSS APPLY
        (
            SELECT CAST(i.quantity * i.unit_price                         AS DECIMAL(12, 2)) AS gross,
                   CAST(ROUND(i.quantity * i.unit_price * i.discount, 2)  AS DECIMAL(12, 2)) AS disc,
                   CAST(i.quantity * COALESCE(p.unit_cost, 0)             AS DECIMAL(12, 2)) AS cost
        ) AS m;
        SET @rows = @@ROWCOUNT;
        EXEC audit.log_step @run_id, 'fact_sales', @rows;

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
