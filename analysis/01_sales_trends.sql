/*
 Monthly revenue trend with month-over-month growth, year-over-year comparison
 and a running total per year.
 Techniques: CTE, LAG, window SUM with frame, NULLIF for safe division.
*/
USE RetailDW;
GO

WITH monthly AS
(
    SELECT d.[year], d.[month], d.year_month,
           SUM(f.net_amount)          AS revenue,
           SUM(f.profit_amount)       AS profit,
           COUNT(DISTINCT f.order_id) AS orders
    FROM gold.fact_sales AS f
    JOIN gold.dim_date   AS d ON d.date_key = f.order_date_key
    WHERE f.order_status NOT IN (N'Cancelled', N'Returned')
    GROUP BY d.[year], d.[month], d.year_month
)
SELECT
    year_month,
    revenue,
    orders,
    CAST(revenue / orders AS DECIMAL(10, 2))                                   AS avg_order_value,
    CAST(100.0 * profit / revenue AS DECIMAL(5, 1))                            AS margin_pct,
    CAST(100.0 * (revenue - LAG(revenue) OVER (ORDER BY [year], [month]))
         / NULLIF(LAG(revenue) OVER (ORDER BY [year], [month]), 0) AS DECIMAL(6, 1)) AS mom_growth_pct,
    LAG(revenue, 12) OVER (ORDER BY [year], [month])                           AS revenue_same_month_last_year,
    SUM(revenue) OVER (PARTITION BY [year] ORDER BY [month]
                       ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)       AS ytd_revenue
FROM monthly
ORDER BY [year], [month];
