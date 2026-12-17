/*
===============================================================================
 Data quality checks
 Each check returns the number of offending rows. FAIL rows mean the pipeline
 produced bad data; INFO rows are reported but expected (e.g. orphan orders).
===============================================================================
*/
USE RetailDW;
GO

SET NOCOUNT ON;

WITH checks (check_name, severity, offending_rows) AS
(
    -- Silver: keys and cleansing
    SELECT 'silver.customers: duplicate customer_id', 'FAIL',
           (SELECT COUNT(*) FROM (SELECT customer_id FROM silver.customers GROUP BY customer_id HAVING COUNT(*) > 1) x)
    UNION ALL
    SELECT 'silver.customers: untrimmed names', 'FAIL',
           (SELECT COUNT(*) FROM silver.customers WHERE first_name <> TRIM(first_name) OR last_name <> TRIM(last_name))
    UNION ALL
    SELECT 'silver.customers: non-standard gender', 'FAIL',
           (SELECT COUNT(*) FROM silver.customers WHERE gender NOT IN (N'Male', N'Female', N'Unknown'))
    UNION ALL
    SELECT 'silver.customers: country codes not expanded', 'FAIL',
           (SELECT COUNT(*) FROM silver.customers WHERE LEN(country) <= 2)
    UNION ALL
    SELECT 'silver.products: missing unit_cost', 'FAIL',
           (SELECT COUNT(*) FROM silver.products WHERE unit_cost IS NULL)
    UNION ALL
    SELECT 'silver.products: cost higher than list price', 'FAIL',
           (SELECT COUNT(*) FROM silver.products WHERE unit_cost > list_price)
    UNION ALL
    SELECT 'silver.orders: ship_date before order_date', 'FAIL',
           (SELECT COUNT(*) FROM silver.orders WHERE ship_date < order_date)
    UNION ALL
    SELECT 'silver.order_items: non-positive quantity', 'FAIL',
           (SELECT COUNT(*) FROM silver.order_items WHERE quantity <= 0)

    -- Gold: referential integrity and reconciliation
    UNION ALL
    SELECT 'gold.fact_sales: unknown product key', 'FAIL',
           (SELECT COUNT(*) FROM gold.fact_sales WHERE product_key = -1)
    UNION ALL
    SELECT 'gold.fact_sales: net_amount <> gross - discount', 'FAIL',
           (SELECT COUNT(*) FROM gold.fact_sales WHERE net_amount <> gross_amount - discount_amount)
    UNION ALL
    SELECT 'gold.fact_sales: row count differs from silver', 'FAIL',
           ABS((SELECT COUNT(*) FROM gold.fact_sales) - (SELECT COUNT(*) FROM silver.order_items))
    UNION ALL
    SELECT 'gold.fact_sales: orders from unknown customers', 'INFO',
           (SELECT COUNT(DISTINCT order_id) FROM gold.fact_sales WHERE customer_key = -1)
    UNION ALL
    SELECT 'silver.products: costs imputed', 'INFO',
           (SELECT COUNT(*) FROM silver.products WHERE cost_is_estimated = 1)
    UNION ALL
    SELECT 'bronze -> silver: duplicate customers removed', 'INFO',
           (SELECT COUNT(*) FROM bronze.customers) - (SELECT COUNT(*) FROM silver.customers)
)
SELECT
    check_name,
    offending_rows,
    CASE WHEN severity = 'INFO' THEN 'INFO'
         WHEN offending_rows = 0 THEN 'PASS'
         ELSE 'FAIL' END AS result
FROM checks
ORDER BY CASE WHEN severity = 'INFO' THEN 1 ELSE 0 END, check_name;
