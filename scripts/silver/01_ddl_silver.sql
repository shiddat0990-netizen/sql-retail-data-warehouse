/*
===============================================================================
 Silver layer DDL
 Typed, cleansed and de-duplicated tables, plus a helper to parse the mixed
 date formats that arrive from the source systems.
===============================================================================
*/
USE RetailDW;
GO

/* Source exports mix 'yyyy-mm-dd', 'yyyymmdd' and 'dd/mm/yyyy'. */
CREATE OR ALTER FUNCTION silver.fn_parse_date (@value NVARCHAR(50))
RETURNS DATE
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @v NVARCHAR(50) = NULLIF(TRIM(@value), N'');
    RETURN CASE
        WHEN @v LIKE N'[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' THEN TRY_CONVERT(DATE, @v, 23)
        WHEN @v LIKE N'[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'   THEN TRY_CONVERT(DATE, @v, 112)
        WHEN @v LIKE N'[0-9][0-9]/[0-9][0-9]/[0-9][0-9][0-9][0-9]' THEN TRY_CONVERT(DATE, @v, 103)
    END;
END;
GO

DROP TABLE IF EXISTS silver.order_items;
DROP TABLE IF EXISTS silver.orders;
DROP TABLE IF EXISTS silver.products;
DROP TABLE IF EXISTS silver.customers;
GO

CREATE TABLE silver.customers
(
    customer_id    INT           NOT NULL PRIMARY KEY,
    first_name     NVARCHAR(50)  NOT NULL,
    last_name      NVARCHAR(50)  NOT NULL,
    email          NVARCHAR(150) NULL,
    gender         NVARCHAR(10)  NOT NULL,   -- Male / Female / Unknown
    marital_status NVARCHAR(10)  NOT NULL,   -- Single / Married / Unknown
    country        NVARCHAR(60)  NOT NULL,
    created_at     DATE          NULL,
    dwh_loaded_at  DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE silver.products
(
    product_id        INT            NOT NULL PRIMARY KEY,
    product_name      NVARCHAR(100)  NOT NULL,
    category          NVARCHAR(50)   NOT NULL,
    subcategory       NVARCHAR(50)   NOT NULL,
    unit_cost         DECIMAL(10, 2) NOT NULL,
    list_price        DECIMAL(10, 2) NOT NULL,
    cost_is_estimated BIT            NOT NULL,   -- 1 = cost was missing and imputed
    launched_at       DATE           NULL,
    dwh_loaded_at     DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE silver.orders
(
    order_id      INT          NOT NULL PRIMARY KEY,
    customer_id   INT          NOT NULL,
    order_date    DATE         NOT NULL,
    ship_date     DATE         NULL,          -- NULL when cancelled or invalid
    status        NVARCHAR(20) NOT NULL,
    channel       NVARCHAR(20) NOT NULL,
    dwh_loaded_at DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

CREATE TABLE silver.order_items
(
    order_id      INT            NOT NULL REFERENCES silver.orders(order_id),
    line_no       INT            NOT NULL,
    product_id    INT            NOT NULL REFERENCES silver.products(product_id),
    quantity      INT            NOT NULL CHECK (quantity > 0),
    unit_price    DECIMAL(10, 2) NOT NULL,
    discount      DECIMAL(4, 2)  NOT NULL CHECK (discount BETWEEN 0 AND 1),
    dwh_loaded_at DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT pk_silver_order_items PRIMARY KEY (order_id, line_no)
);
GO
