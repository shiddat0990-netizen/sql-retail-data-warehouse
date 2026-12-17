/*
===============================================================================
 Gold layer DDL: star schema
   gold.dim_date      calendar dimension (populated once)
   gold.dim_customer  SCD Type 1, surrogate key, unknown member = -1
   gold.dim_product   SCD Type 1, surrogate key, unknown member = -1
   gold.fact_sales    grain = one order line
===============================================================================
*/
USE RetailDW;
GO

DROP VIEW  IF EXISTS gold.vw_sales;
DROP TABLE IF EXISTS gold.fact_sales;
DROP TABLE IF EXISTS gold.dim_customer;
DROP TABLE IF EXISTS gold.dim_product;
DROP TABLE IF EXISTS gold.dim_date;
GO

/* ---------------- dim_date ---------------- */
CREATE TABLE gold.dim_date
(
    date_key      INT          NOT NULL PRIMARY KEY,   -- yyyymmdd
    full_date     DATE         NOT NULL UNIQUE,
    [year]        SMALLINT     NOT NULL,
    [quarter]     TINYINT      NOT NULL,
    [month]       TINYINT      NOT NULL,
    month_name    NVARCHAR(10) NOT NULL,
    year_month    CHAR(7)      NOT NULL,               -- 2024-03
    day_of_month  TINYINT      NOT NULL,
    day_of_week   TINYINT      NOT NULL,               -- 1 = Monday
    day_name      NVARCHAR(10) NOT NULL,
    is_weekend    BIT          NOT NULL
);
GO

WITH n AS
(
    SELECT TOP (DATEDIFF(DAY, '2022-01-01', '2026-12-31') + 1)
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
),
d AS (SELECT DATEADD(DAY, i, CAST('2022-01-01' AS DATE)) AS dt FROM n)
INSERT gold.dim_date
SELECT
    CONVERT(INT, FORMAT(dt, 'yyyyMMdd')),
    dt,
    YEAR(dt),
    DATEPART(QUARTER, dt),
    MONTH(dt),
    DATENAME(MONTH, dt),
    FORMAT(dt, 'yyyy-MM'),
    DAY(dt),
    (DATEPART(WEEKDAY, dt) + @@DATEFIRST - 2) % 7 + 1,
    DATENAME(WEEKDAY, dt),
    CASE WHEN (DATEPART(WEEKDAY, dt) + @@DATEFIRST - 2) % 7 + 1 IN (6, 7) THEN 1 ELSE 0 END
FROM d;
GO

/* ---------------- dim_customer ---------------- */
CREATE TABLE gold.dim_customer
(
    customer_key   INT IDENTITY(1,1) PRIMARY KEY,
    customer_id    INT           NOT NULL UNIQUE,      -- business key
    full_name      NVARCHAR(101) NOT NULL,
    email          NVARCHAR(150) NULL,
    gender         NVARCHAR(10)  NOT NULL,
    marital_status NVARCHAR(10)  NOT NULL,
    country        NVARCHAR(60)  NOT NULL,
    created_at     DATE          NULL,
    dwh_updated_at DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME()
);

SET IDENTITY_INSERT gold.dim_customer ON;
INSERT gold.dim_customer (customer_key, customer_id, full_name, gender, marital_status, country)
VALUES (-1, -1, N'Unknown customer', N'Unknown', N'Unknown', N'Unknown');
SET IDENTITY_INSERT gold.dim_customer OFF;
GO

/* ---------------- dim_product ---------------- */
CREATE TABLE gold.dim_product
(
    product_key       INT IDENTITY(1,1) PRIMARY KEY,
    product_id        INT            NOT NULL UNIQUE,  -- business key
    product_name      NVARCHAR(100)  NOT NULL,
    category          NVARCHAR(50)   NOT NULL,
    subcategory       NVARCHAR(50)   NOT NULL,
    unit_cost         DECIMAL(10, 2) NULL,
    list_price        DECIMAL(10, 2) NULL,
    cost_is_estimated BIT            NOT NULL DEFAULT 0,
    launched_at       DATE           NULL,
    dwh_updated_at    DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME()
);

SET IDENTITY_INSERT gold.dim_product ON;
INSERT gold.dim_product (product_key, product_id, product_name, category, subcategory)
VALUES (-1, -1, N'Unknown product', N'Unknown', N'Unknown');
SET IDENTITY_INSERT gold.dim_product OFF;
GO

/* ---------------- fact_sales ---------------- */
CREATE TABLE gold.fact_sales
(
    order_id        INT            NOT NULL,
    line_no         INT            NOT NULL,
    order_date_key  INT            NOT NULL REFERENCES gold.dim_date(date_key),
    ship_date_key   INT            NULL     REFERENCES gold.dim_date(date_key),
    customer_key    INT            NOT NULL REFERENCES gold.dim_customer(customer_key),
    product_key     INT            NOT NULL REFERENCES gold.dim_product(product_key),
    channel         NVARCHAR(20)   NOT NULL,
    order_status    NVARCHAR(20)   NOT NULL,
    quantity        INT            NOT NULL,
    unit_price      DECIMAL(10, 2) NOT NULL,
    discount_pct    DECIMAL(4, 2)  NOT NULL,
    gross_amount    DECIMAL(12, 2) NOT NULL,   -- quantity * unit_price
    discount_amount DECIMAL(12, 2) NOT NULL,
    net_amount      DECIMAL(12, 2) NOT NULL,   -- gross - discount
    cost_amount     DECIMAL(12, 2) NOT NULL,
    profit_amount   DECIMAL(12, 2) NOT NULL,   -- net - cost
    CONSTRAINT pk_fact_sales PRIMARY KEY (order_id, line_no)
);

CREATE INDEX ix_fact_sales_order_date ON gold.fact_sales (order_date_key) INCLUDE (net_amount, profit_amount);
CREATE INDEX ix_fact_sales_customer   ON gold.fact_sales (customer_key);
CREATE INDEX ix_fact_sales_product    ON gold.fact_sales (product_key);
GO

/* Flat view for BI tools / ad-hoc analysis. Excludes cancelled and returned orders. */
CREATE VIEW gold.vw_sales
AS
SELECT
    f.order_id, f.line_no, d.full_date AS order_date, d.[year], d.[quarter], d.year_month,
    c.customer_id, c.full_name AS customer_name, c.country,
    p.product_name, p.category, p.subcategory,
    f.channel, f.quantity, f.net_amount, f.cost_amount, f.profit_amount
FROM gold.fact_sales   AS f
JOIN gold.dim_date     AS d ON d.date_key     = f.order_date_key
JOIN gold.dim_customer AS c ON c.customer_key = f.customer_key
JOIN gold.dim_product  AS p ON p.product_key  = f.product_key
WHERE f.order_status NOT IN (N'Cancelled', N'Returned');
GO
