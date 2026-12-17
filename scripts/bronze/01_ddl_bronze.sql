/*
===============================================================================
 Bronze layer DDL
 Raw landing tables. Every column is NVARCHAR so that a bad value in the source
 never breaks the load: typing and validation happen in the Silver layer.
===============================================================================
*/
USE RetailDW;
GO

DROP TABLE IF EXISTS bronze.customers;
CREATE TABLE bronze.customers
(
    customer_id    NVARCHAR(50),
    first_name     NVARCHAR(100),
    last_name      NVARCHAR(100),
    email          NVARCHAR(200),
    gender         NVARCHAR(20),
    marital_status NVARCHAR(20),
    country        NVARCHAR(100),
    created_at     NVARCHAR(50)
);
GO

DROP TABLE IF EXISTS bronze.products;
CREATE TABLE bronze.products
(
    product_id   NVARCHAR(50),
    product_name NVARCHAR(200),
    category     NVARCHAR(100),
    subcategory  NVARCHAR(100),
    unit_cost    NVARCHAR(50),
    list_price   NVARCHAR(50),
    launched_at  NVARCHAR(50)
);
GO

DROP TABLE IF EXISTS bronze.orders;
CREATE TABLE bronze.orders
(
    order_id    NVARCHAR(50),
    customer_id NVARCHAR(50),
    order_date  NVARCHAR(50),
    ship_date   NVARCHAR(50),
    status      NVARCHAR(50),
    channel     NVARCHAR(50)
);
GO

DROP TABLE IF EXISTS bronze.order_items;
CREATE TABLE bronze.order_items
(
    order_id   NVARCHAR(50),
    line_no    NVARCHAR(50),
    product_id NVARCHAR(50),
    quantity   NVARCHAR(50),
    unit_price NVARCHAR(50),
    discount   NVARCHAR(50)
);
GO
