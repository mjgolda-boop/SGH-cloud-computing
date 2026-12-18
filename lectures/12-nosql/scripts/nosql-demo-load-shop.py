"""Load demo data into the DynamoDB table used in the Session 12 demo.

Run by nosql-demo-dynamodb-aws.sh, or on its own after creating the table
with Terraform:  TABLE=Shop python3 nosql-demo-load-shop.py

One table, three kinds of items (single-table design):
  customer profile   PK=CUST#<id>   SK=PROFILE
  order              PK=CUST#<id>   SK=ORDER#<date>#<order id>
                     GSI1PK=STATUS#<status>   GSI1SK=<date>
  product            PK=PROD#<id>   SK=META     (stock counter)

The data is random but repeatable (fixed seed), so every run gives the
same customers, orders and stock levels.
"""
import os
import random
from datetime import date, timedelta
from decimal import Decimal

import boto3

TABLE = os.environ.get("TABLE", "Shop")
CUSTOMERS = 500
ORDERS = 5000
PRODUCTS = 20
STATUSES = ["NEW", "PAID", "SHIPPED", "DELIVERED", "CANCELLED"]
CITIES = ["Warszawa", "Kraków", "Gdańsk", "Wrocław", "Poznań", "Łódź"]

random.seed(12)
table = boto3.resource("dynamodb").Table(TABLE)

with table.batch_writer() as batch:
    for c in range(1, CUSTOMERS + 1):
        batch.put_item(Item={
            "PK": f"CUST#{c}", "SK": "PROFILE",
            "name": f"Customer {c}", "city": random.choice(CITIES),
        })
    for p in range(1, PRODUCTS + 1):
        batch.put_item(Item={
            "PK": f"PROD#{p}", "SK": "META",
            "name": "Kettle" if p == 7 else f"Product {p}",
            "price": Decimal(str(round(random.uniform(10, 500), 2))),
            "stock": 3 if p == 7 else random.randint(20, 200),  # PROD#7: only 3 kettles left
        })
    start = date(2026, 1, 1)
    for o in range(1, ORDERS + 1):
        c = random.randint(1, CUSTOMERS)
        d = (start + timedelta(days=random.randint(0, 340))).isoformat()
        status = random.choice(STATUSES)
        batch.put_item(Item={
            "PK": f"CUST#{c}", "SK": f"ORDER#{d}#{o:05d}",
            "total": Decimal(str(round(random.uniform(20, 900), 2))),
            "status": status,
            "GSI1PK": f"STATUS#{status}", "GSI1SK": d,
        })

print(f"Loaded {CUSTOMERS} customers, {PRODUCTS} products and {ORDERS} orders into {TABLE}")
