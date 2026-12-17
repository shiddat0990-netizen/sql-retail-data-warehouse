/*
 Product performance: top 3 products by profit in each category, and each
 product's share of its category revenue.
 Techniques: DENSE_RANK, window SUM over a partition, percentage of total.
*/
USE RetailDW;
GO

WITH product_sales AS
(
    SELECT p.category, p.product_name,
           SUM(f.quantity)      AS units_sold,
           SUM(f.net_amount)    AS revenue,
           SUM(f.profit_amount) AS profit
    FROM gold.fact_sales  AS f
    JOIN gold.dim_product AS p ON p.product_key = f.product_key
    WHERE f.order_status NOT IN (N'Cancelled', N'Returned')
    GROUP BY p.category, p.product_name
),
ranked AS
(
    SELECT *,
           DENSE_RANK() OVER (PARTITION BY category ORDER BY profit DESC)               AS profit_rank,
           CAST(100.0 * revenue / SUM(revenue) OVER (PARTITION BY category) AS DECIMAL(5, 1)) AS pct_of_category_revenue
    FROM product_sales
)
SELECT category, profit_rank, product_name, units_sold, revenue, profit, pct_of_category_revenue
FROM ranked
WHERE profit_rank <= 3
ORDER BY category, profit_rank;
