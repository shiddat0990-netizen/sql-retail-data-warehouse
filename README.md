# Retail Data Warehouse in SQL Server (T-SQL)

An end-to-end data warehouse built in **SQL Server with T-SQL only**, following the **Medallion architecture** (Bronze → Silver → Gold). Raw CSV exports from two source systems (CRM and ERP) are loaded, cleansed and modelled into a **star schema**, then used for business analysis.

![SQL Server](https://img.shields.io/badge/SQL%20Server-2022-CC2927?logo=microsoftsqlserver&logoColor=white)
![T-SQL](https://img.shields.io/badge/T--SQL-stored%20procedures-0078D4)
![Architecture](https://img.shields.io/badge/architecture-medallion-117865)

---

## Architecture

```mermaid
flowchart LR
    subgraph Sources
        CRM[CRM<br/>customers.csv]
        ERP[ERP<br/>products / orders / order_items]
    end
    subgraph RetailDW [SQL Server: RetailDW]
        B[(Bronze<br/>raw, all NVARCHAR)]
        S[(Silver<br/>typed, cleansed, de-duplicated)]
        G[(Gold<br/>star schema)]
        A[(audit<br/>run and step logs)]
    end
    CRM -- BULK INSERT --> B
    ERP -- BULK INSERT --> B
    B -- silver.load_silver --> S
    S -- gold.load_gold --> G
    G --> R[Analysis queries / BI]
    B -.-> A
    S -.-> A
    G -.-> A
```

| Layer | Purpose | Load type | Object |
|---|---|---|---|
| **Bronze** | Land source files exactly as they arrive | Truncate + `BULK INSERT` | `bronze.load_bronze` |
| **Silver** | Type, cleanse, standardise and de-duplicate | Full refresh in one transaction | `silver.load_silver` |
| **Gold** | Star schema for reporting | `MERGE` dimensions (SCD 1), full refresh of the fact | `gold.load_gold` |
| **Audit** | Run status, duration, rows per step, errors | Written by every procedure | `audit.etl_run_log`, `audit.etl_step_log` |

## Data model (Gold)

```mermaid
erDiagram
    fact_sales }o--|| dim_date : order_date_key
    fact_sales }o--|| dim_customer : customer_key
    fact_sales }o--|| dim_product : product_key
    fact_sales {
        int order_id PK
        int line_no PK
        int order_date_key FK
        int customer_key FK
        int product_key FK
        decimal net_amount
        decimal cost_amount
        decimal profit_amount
    }
    dim_customer {
        int customer_key PK
        int customer_id
        string full_name
        string country
    }
    dim_product {
        int product_key PK
        int product_id
        string category
        decimal unit_cost
    }
    dim_date {
        int date_key PK
        date full_date
        int year
        int quarter
    }
```

- **Grain:** one row per order line.
- **Surrogate keys** with an **unknown member (`-1`)**, so orders for customers that are missing from the CRM are still counted rather than dropped.
- **SCD Type 1** dimensions loaded with `MERGE ... WHEN MATCHED AND EXISTS (... EXCEPT ...)`, which updates only rows that really changed and handles NULLs correctly.

## Data quality issues handled

The generator (`data/generate_data.py`) injects the kind of problems real exports have. The Silver layer fixes them:

| Issue in source | Fix in Silver |
|---|---|
| Duplicate customers (CRM re-exports) | Keep the latest record per `customer_id` with `ROW_NUMBER()` |
| Leading or trailing spaces, upper-case e-mails | `TRIM`, `LOWER` |
| Gender as `M`, `male`, `F`, `n/a`, blank | Standardised to `Male`, `Female`, `Unknown` |
| Country codes (`UZ`, `DE`, `UK`) mixed with names | Mapped to full country names |
| Mixed date formats (`yyyy-mm-dd`, `yyyymmdd`, `dd/mm/yyyy`) | `silver.fn_parse_date` with pattern matching and `TRY_CONVERT` |
| Missing product cost | Imputed from the subcategory's average cost-to-price ratio, flagged `cost_is_estimated` |
| Ship date before order date | Set to `NULL` |
| Negative quantities, missing unit prices | `ABS()`, fall back to the list price |
| Orders for unknown customers | Kept and mapped to the `-1` customer member in Gold |

`tests/data_quality_checks.sql` verifies every rule after each run:

```
check_name                                      offending_rows result
gold.fact_sales: net_amount <> gross - discount              0 PASS
gold.fact_sales: row count differs from silver               0 PASS
silver.customers: duplicate customer_id                      0 PASS
silver.orders: ship_date before order_date                   0 PASS
...
bronze -> silver: duplicate customers removed               20 INFO
gold.fact_sales: orders from unknown customers              28 INFO
```

## Analysis

| Query | Question answered | T-SQL techniques |
|---|---|---|
| [`01_sales_trends.sql`](analysis/01_sales_trends.sql) | How is revenue trending month over month and year over year? | `LAG`, running totals with window frames |
| [`02_product_performance.sql`](analysis/02_product_performance.sql) | Which products drive profit in each category? | `DENSE_RANK`, share of partition total |
| [`03_customer_rfm_segments.sql`](analysis/03_customer_rfm_segments.sql) | Who are the Champions, and who is At Risk? | RFM scoring with `NTILE` |
| [`04_cohort_retention.sql`](analysis/04_cohort_retention.sql) | Do customers come back after their first purchase? | Cohorts, conditional aggregation pivot |

Sample output (RFM segments):

```
segment          customers avg_recency_days avg_orders avg_spend
Loyal                  127               58        9.2  10991.56
Champions               82               32       11.6  17001.19
At Risk                 91              211        9.6  11932.66
Hibernating            109              279        5.4   6914.47
```

## How to run

**Requirements:** SQL Server 2019 or later (Developer or Express edition is fine), Windows authentication, Python 3.9+ (standard library only).

```powershell
git clone https://github.com/shiddat0990-netizen/sql-retail-data-warehouse.git
cd sql-retail-data-warehouse
.\run_pipeline.ps1                     # local default instance
.\run_pipeline.ps1 -Server ".\SQLEXPRESS"
```

The script generates the data, copies the CSVs to `C:\RetailDW\raw` (a folder the SQL Server service account can read), creates all objects, runs the three layers and prints the data quality report. It drops and recreates the `RetailDW` database each time.

To run the steps by hand in SSMS, execute the scripts in `scripts/` in order, then:

```sql
EXEC bronze.load_bronze @data_path = N'C:\RetailDW\raw';
EXEC silver.load_silver;
EXEC gold.load_gold;
SELECT * FROM audit.etl_run_log ORDER BY run_id DESC;
```

## Project structure

```
├── data/
│   ├── generate_data.py        # synthetic, deliberately messy source data
│   └── raw/                    # generated CSV files
├── scripts/
│   ├── 00_init_database.sql    # database, schemas, audit tables and procedures
│   ├── bronze/                 # raw tables + BULK INSERT procedure
│   ├── silver/                 # typed tables, date parser, cleansing procedure
│   └── gold/                   # star schema, MERGE loads, reporting view
├── tests/data_quality_checks.sql
├── analysis/                   # business questions answered in T-SQL
└── run_pipeline.ps1            # one-command build
```

## Skills demonstrated

Dimensional modelling · Medallion architecture · `BULK INSERT` and dynamic SQL · stored procedures with `TRY/CATCH` and transactions · `MERGE` for SCD Type 1 · window functions · data quality testing · ETL audit logging · indexing a fact table
