/*
 Quarterly cohort retention: of the customers whose first order was in a given
 quarter, what share ordered again 1, 2, 3 ... quarters later?
 Techniques: MIN() OVER for first purchase, date arithmetic, conditional
 aggregation to pivot the result.
*/
USE RetailDW;
GO

WITH orders AS
(
    SELECT DISTINCT f.customer_key, d.[year] * 4 + d.[quarter] - 1 AS quarter_index
    FROM gold.fact_sales AS f
    JOIN gold.dim_date   AS d ON d.date_key = f.order_date_key
    WHERE f.customer_key <> -1
      AND f.order_status NOT IN (N'Cancelled', N'Returned')
),
with_cohort AS
(
    SELECT customer_key, quarter_index,
           MIN(quarter_index) OVER (PARTITION BY customer_key) AS cohort_index
    FROM orders
),
activity AS
(
    SELECT cohort_index, quarter_index - cohort_index AS quarters_since_first, COUNT(*) AS active_customers
    FROM with_cohort
    GROUP BY cohort_index, quarter_index - cohort_index
)
SELECT
    CONCAT(cohort_index / 4, '-Q', cohort_index % 4 + 1)                            AS cohort,
    MAX(CASE WHEN quarters_since_first = 0 THEN active_customers END)              AS cohort_size,
    CAST(100.0 * MAX(CASE WHEN quarters_since_first = 1 THEN active_customers END)
         / MAX(CASE WHEN quarters_since_first = 0 THEN active_customers END) AS DECIMAL(5, 1)) AS q1_pct,
    CAST(100.0 * MAX(CASE WHEN quarters_since_first = 2 THEN active_customers END)
         / MAX(CASE WHEN quarters_since_first = 0 THEN active_customers END) AS DECIMAL(5, 1)) AS q2_pct,
    CAST(100.0 * MAX(CASE WHEN quarters_since_first = 3 THEN active_customers END)
         / MAX(CASE WHEN quarters_since_first = 0 THEN active_customers END) AS DECIMAL(5, 1)) AS q3_pct,
    CAST(100.0 * MAX(CASE WHEN quarters_since_first = 4 THEN active_customers END)
         / MAX(CASE WHEN quarters_since_first = 0 THEN active_customers END) AS DECIMAL(5, 1)) AS q4_pct
FROM activity
GROUP BY cohort_index
ORDER BY cohort_index;
