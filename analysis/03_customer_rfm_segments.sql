/*
 RFM customer segmentation (Recency, Frequency, Monetary).
 Each customer gets a 1-5 score per dimension with NTILE, then a segment label.
 Techniques: NTILE, DATEDIFF against the latest order date, CASE segmentation.
*/
USE RetailDW;
GO

WITH customer_stats AS
(
    SELECT c.customer_id, c.full_name, c.country,
           MAX(d.full_date)           AS last_order_date,
           COUNT(DISTINCT f.order_id) AS frequency,
           SUM(f.net_amount)          AS monetary
    FROM gold.fact_sales   AS f
    JOIN gold.dim_customer AS c ON c.customer_key = f.customer_key
    JOIN gold.dim_date     AS d ON d.date_key     = f.order_date_key
    WHERE f.customer_key <> -1
      AND f.order_status NOT IN (N'Cancelled', N'Returned')
    GROUP BY c.customer_id, c.full_name, c.country
),
scored AS
(
    SELECT *,
           DATEDIFF(DAY, last_order_date, MAX(last_order_date) OVER ()) AS recency_days,
           NTILE(5) OVER (ORDER BY last_order_date ASC) AS r_score,   -- 5 = most recent
           NTILE(5) OVER (ORDER BY frequency ASC)       AS f_score,
           NTILE(5) OVER (ORDER BY monetary ASC)        AS m_score
    FROM customer_stats
),
segmented AS
(
    SELECT *,
           CASE
               WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
               WHEN r_score >= 3 AND f_score >= 3                  THEN 'Loyal'
               WHEN r_score >= 4 AND f_score <= 2                  THEN 'New / Promising'
               WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
               WHEN r_score <= 2 AND f_score <= 2                  THEN 'Hibernating'
               ELSE 'Needs Attention'
           END AS segment
    FROM scored
)
SELECT segment,
       COUNT(*)                                 AS customers,
       CAST(AVG(recency_days * 1.0) AS INT)     AS avg_recency_days,
       CAST(AVG(frequency * 1.0) AS DECIMAL(5, 1)) AS avg_orders,
       CAST(AVG(monetary) AS DECIMAL(12, 2))    AS avg_spend,
       SUM(monetary)                            AS total_spend
FROM segmented
GROUP BY segment
ORDER BY total_spend DESC;
