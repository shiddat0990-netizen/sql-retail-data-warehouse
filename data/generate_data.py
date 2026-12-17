"""
Generate a synthetic, deliberately *messy* retail dataset for the warehouse.

The raw files imitate exports from two source systems:
  - CRM  -> customers.csv
  - ERP  -> products.csv, orders.csv, order_items.csv

Data quality issues are injected on purpose so the Silver layer has real
cleansing work to do: duplicate customers, untrimmed text, inconsistent codes,
mixed date formats, missing prices, negative quantities, bad ship dates, etc.

Usage:
    python data/generate_data.py
"""
from __future__ import annotations

import csv
import random
import datetime as dt
from pathlib import Path

SEED = 42
OUT_DIR = Path(__file__).resolve().parent / "raw"

N_CUSTOMERS = 500
N_ORDERS = 5000
START_DATE = dt.date(2023, 1, 1)
END_DATE = dt.date(2025, 12, 31)

FIRST_NAMES = [
    "Aziz", "Dilnoza", "Jasur", "Madina", "Bekzod", "Nilufar", "Sardor", "Kamola",
    "Timur", "Malika", "Rustam", "Zarina", "Otabek", "Shahlo", "Javohir", "Gulnora",
    "Anna", "James", "Maria", "David", "Elena", "Omar", "Sofia", "Lucas",
]
LAST_NAMES = [
    "Karimov", "Rakhimova", "Tursunov", "Yusupova", "Aliyev", "Saidova", "Nazarov",
    "Ismoilova", "Smith", "Garcia", "Muller", "Rossi", "Ivanova", "Kim", "Chen",
]
COUNTRIES = ["Uzbekistan", "Kazakhstan", "Kyrgyzstan", "Turkey", "Germany", "United Kingdom"]
COUNTRY_VARIANTS = {"Uzbekistan": ["UZ", "uzbekistan "], "Germany": ["DE"], "United Kingdom": ["UK"]}

CATALOG = {
    "Electronics": {
        "Laptops": [("Laptop Pro 14", 950), ("Laptop Air 13", 780), ("Gaming Laptop 16", 1450)],
        "Phones": [("Smartphone X", 699), ("Smartphone Lite", 329), ("Smartphone Max", 1099)],
        "Accessories": [("Wireless Mouse", 25), ("Mechanical Keyboard", 89), ("USB-C Hub", 45),
                        ("Noise Cancelling Headphones", 199), ("Power Bank 20000mAh", 39)],
    },
    "Home": {
        "Kitchen": [("Coffee Maker", 120), ("Blender", 75), ("Air Fryer", 140), ("Kettle", 35)],
        "Furniture": [("Office Chair", 230), ("Standing Desk", 420), ("Bookshelf", 110)],
    },
    "Sports": {
        "Fitness": [("Yoga Mat", 30), ("Dumbbell Set", 85), ("Resistance Bands", 20)],
        "Outdoor": [("Camping Tent", 160), ("Hiking Backpack", 95), ("Water Bottle", 18)],
    },
}
CHANNELS = ["Online", "Store", "Mobile App"]
STATUSES = ["Delivered"] * 8 + ["Shipped", "Cancelled", "Returned"]


def rand_date(rng: random.Random, start: dt.date, end: dt.date) -> dt.date:
    return start + dt.timedelta(days=rng.randint(0, (end - start).days))


def messy_date(rng: random.Random, d: dt.date) -> str:
    """Most dates are ISO; a few come in other formats like real exports do."""
    r = rng.random()
    if r < 0.90:
        return d.isoformat()
    if r < 0.96:
        return d.strftime("%Y%m%d")
    return d.strftime("%d/%m/%Y")


def write_csv(name: str, header: list[str], rows: list[list]) -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    path = OUT_DIR / name
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(rows)
    print(f"  {name:<16} {len(rows):>6} rows")


def build_customers(rng: random.Random) -> list[list]:
    rows = []
    for cid in range(1, N_CUSTOMERS + 1):
        first, last = rng.choice(FIRST_NAMES), rng.choice(LAST_NAMES)
        country = rng.choice(COUNTRIES)
        if country in COUNTRY_VARIANTS and rng.random() < 0.25:
            country = rng.choice(COUNTRY_VARIANTS[country])
        if rng.random() < 0.08:
            first = f"  {first} "                       # untrimmed text
        email = f"{first.strip().lower()}.{last.lower()}{cid}@example.com"
        if rng.random() < 0.05:
            email = email.upper()
        if rng.random() < 0.03:
            email = ""                                   # missing email
        gender = rng.choice(["M", "F", "Male", "Female", "m", "f", "", "n/a"])
        marital = rng.choice(["S", "M", "Single", "Married", ""])
        created = rand_date(rng, dt.date(2022, 1, 1), dt.date(2024, 6, 30))
        rows.append([cid, first, last, email, gender, marital, country, messy_date(rng, created)])

    # Duplicates: CRM re-exports updated versions of ~4% of customers.
    for row in rng.sample(rows, k=int(N_CUSTOMERS * 0.04)):
        dup = list(row)
        dup[6] = rng.choice(COUNTRIES)
        dup[7] = rand_date(rng, dt.date(2024, 7, 1), dt.date(2025, 6, 30)).isoformat()
        rows.append(dup)
    rng.shuffle(rows)
    return rows


def build_products(rng: random.Random) -> tuple[list[list], dict[int, float]]:
    rows, prices, pid = [], {}, 100
    for category, subcats in CATALOG.items():
        for subcat, items in subcats.items():
            for name, price in items:
                pid += 1
                cost = round(price * rng.uniform(0.55, 0.75), 2)
                cost_out = "" if rng.random() < 0.06 else cost           # missing cost
                cat_out = category.upper() if rng.random() < 0.15 else category
                launched = rand_date(rng, dt.date(2021, 1, 1), dt.date(2023, 6, 30))
                rows.append([pid, f"{name} ", cat_out, subcat, cost_out, price, messy_date(rng, launched)])
                prices[pid] = price
    return rows, prices


def build_orders(rng: random.Random, prices: dict[int, float]) -> tuple[list[list], list[list]]:
    orders, items = [], []
    product_ids = list(prices)
    for oid in range(100001, 100001 + N_ORDERS):
        cid = rng.randint(1, N_CUSTOMERS)
        if rng.random() < 0.005:
            cid = rng.randint(9000, 9999)                 # orphan customer id
        order_date = rand_date(rng, START_DATE, END_DATE)
        ship_date = order_date + dt.timedelta(days=rng.randint(1, 7))
        if rng.random() < 0.01:
            ship_date = order_date - dt.timedelta(days=rng.randint(1, 5))   # invalid
        status = rng.choice(STATUSES)
        ship_out = "" if status == "Cancelled" else messy_date(rng, ship_date)
        orders.append([oid, cid, messy_date(rng, order_date), ship_out, status, rng.choice(CHANNELS)])

        for line in range(1, rng.randint(1, 4) + 1):
            pid = rng.choice(product_ids)
            qty = rng.choices([1, 2, 3, 4, 5], weights=[55, 25, 10, 6, 4])[0]
            if rng.random() < 0.01:
                qty = -qty                                # sign error in source
            price = prices[pid]
            price_out = "" if rng.random() < 0.02 else price   # missing price
            discount = rng.choice([0, 0, 0, 0.05, 0.10, 0.15])
            items.append([oid, line, pid, qty, price_out, discount])
    return orders, items


def main() -> None:
    rng = random.Random(SEED)
    print(f"Writing raw files to {OUT_DIR}")
    customers = build_customers(rng)
    products, prices = build_products(rng)
    orders, items = build_orders(rng, prices)

    write_csv("customers.csv",
              ["customer_id", "first_name", "last_name", "email", "gender", "marital_status", "country", "created_at"],
              customers)
    write_csv("products.csv",
              ["product_id", "product_name", "category", "subcategory", "unit_cost", "list_price", "launched_at"],
              products)
    write_csv("orders.csv",
              ["order_id", "customer_id", "order_date", "ship_date", "status", "channel"],
              orders)
    write_csv("order_items.csv",
              ["order_id", "line_no", "product_id", "quantity", "unit_price", "discount"],
              items)


if __name__ == "__main__":
    main()
