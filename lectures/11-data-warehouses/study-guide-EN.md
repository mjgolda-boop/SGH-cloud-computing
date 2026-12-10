# Cloud data warehouses: read less, pay less

**Cloud Computing · SGH Warsaw School of Economics · Michał Gołda**

Study notes for Session 11. Read them after class to review, or before class to get more out of the live demo. Each section follows one stop of the lecture, in the same order.

---

## What you should be able to do after this session

1. Explain **why a data warehouse is fast**: four tricks, none of them magic.
2. Compare **Amazon Redshift**, **Google BigQuery** and **Azure Synapse / Microsoft Fabric**, and see them as three ways of building the same idea.
3. **Estimate what a query will cost before you run it**, and cut that cost a hundredfold or more with two simple habits.
4. **Recommend a warehouse** and a pricing model to a company, and defend the choice in front of a finance director.

The self-check at the end lets you test yourself on all four.

---

## A story to start: Florida, August 2004

Hurricane Frances is crossing the Caribbean towards the east coast of Florida. In Bentonville, Arkansas, Walmart's chief information officer, Linda Dillman, gets her team together. A few weeks earlier another hurricane, Charley, had hit Florida, so she asks a simple question: **what did people buy in the days before Charley?**

Think about what that question needs. Every receipt from hundreds of stores, over several weeks, compared with normal weeks, product by product. Billions of rows.

They ran it. Some answers were obvious: water, flashlights, batteries. Two were not. The top-selling item before a hurricane was **beer**, and **strawberry Pop-Tarts** sold at about **seven times** their normal rate. Nobody had guessed it. In hindsight it makes sense: no fridge or cooker needed, and children like them. So before Frances made landfall, trucks full of Pop-Tarts and beer were driving down Interstate 95 to the stores in its path.

The New York Times reported that Walmart held **460 terabytes** on its Teradata systems at the time. Today you could rent that much in BigQuery this afternoon with a credit card.

That system was a **data warehouse**: the place where a company keeps its whole history so it can ask questions like this one.

> **Think about it before reading on:** Walmart's checkout system already records every sale. Why not run the hurricane query right there? Think about who else is using that database at two o'clock on a Saturday afternoon.

*Source: C. L. Hays, "What Wal-Mart Knows About Customers' Habits", The New York Times, 14 November 2004.*

---

## Starting point: two jobs, two databases

The answer to the question above: the checkout database and the hurricane query do two different jobs, and those jobs pull a database design in opposite directions.

| | **OLTP** (Session 10) | **OLAP** (today) |
| --- | --- | --- |
| **Job** | Record the sale | Understand the sales |
| **Typical work** | Many tiny writes, one row at a time | Few huge reads over millions of rows |
| **Speed needed** | Milliseconds, because a customer is waiting | Seconds are fine |
| **Users** | Thousands at once | Dozens of analysts and dashboards |
| **Data** | The current state | Years of history |
| **Examples** | RDS, Azure SQL Database, Cloud SQL | Redshift, BigQuery, Synapse / Fabric |

Running the hurricane query on the checkout database would also:

- **slow down the tills**, because a two-year scan fights thousands of cash registers for disk and CPU;
- **miss history**, because operational systems often keep weeks or months, not years;
- **miss context**, because a business question usually needs data from several systems (tills, stock, suppliers) joined together.

> **A data warehouse** is a central, historical copy of the business, built for reading and analysis and filled regularly from the operational systems.

---

## Stop 1. The idea: why warehouses are fast

Before any vendor, learn the four tricks. Products change names every few years; the tricks don't.

### Trick 1: store by column, not by row

Take this query:

```sql
SELECT SUM(amount) FROM sales WHERE sale_date = '2004-08-12';
```

It needs two columns: `sale_date` to filter and `amount` to add up.

- A **row store** (PostgreSQL, SQL Server, the OLTP world) keeps whole rows together in each disk block: date, store, product, quantity, amount, then the next row. That's perfect for the till, because a sale is written in one place. For our query it's terrible: to use two columns, the database reads **every** column of every row.
- A **column store** keeps each column in its own blocks: all the dates, then all the stores, then all the amounts. The query reads only the date blocks and the amount blocks.

With five columns that's 40% of the data instead of 100%. Real fact tables often have 50–100 columns and a typical analytical query touches three or four, so you read **2–3%** of the table. That alone is a 30–50× difference.

The price: inserting **one** row now means touching a block for every column. That's why warehouses hate single-row inserts and love big batches (see the traps in Stop 5).

### Trick 2: squeeze the columns and skip the blocks

Both parts only work because data is stored by column.

- **Compression.** A column holds one kind of value, often repeated. "Warsaw, Warsaw, Warsaw…" twelve thousand times can be stored as "Warsaw × 12,000" (*run-length encoding*), or each city can be replaced by a small number from a dictionary (*dictionary encoding*). Analytical data typically shrinks **5–10×**, and less data on disk means less to read.
- **Block skipping.** Each block remembers the minimum and maximum value inside it. If the table is stored roughly in date order and the query asks for 12 August, the engine doesn't even open the blocks that can't contain that date.

> The fastest way to read data is not to read it at all.

Each vendor has its own name for the skipping part:

| Vendor | Name in the documentation |
| --- | --- |
| Redshift | Sort keys + zone maps |
| BigQuery | Partitioning + clustering |
| Synapse / Fabric | Segment elimination |

### Trick 3: split one query across many machines

This is **MPP**, massively parallel processing. One machine reads a few gigabytes per second; a terabyte takes minutes. A hundred machines, each reading its own hundredth, take seconds.

1. **Split.** A *coordinator* (Redshift: leader node; Synapse: control node; BigQuery: hidden from you) cuts the work into pieces.
2. **Scan in parallel.** Each worker reads only its own slice of the rows.
3. **Combine.** Workers send back small partial results, such as a sum for their quarter of the rows, and the coordinator adds them up.

The hard part is **joins**. If a sale sits on worker 1 and the details of its product sit on worker 3, rows must travel over the network before they can be joined. That exchange is called the **shuffle**, and on a big query it can be the slowest step. Much of warehouse design is about avoiding it. Redshift and Synapse make you think about it (distribution keys); BigQuery decides for you.

### Trick 4: separate storage from compute (the symbol for today)

In the old world, including Walmart's Teradata in 2004, the disks sat inside the machines that did the computing. More storage meant buying more machines with CPUs included; more CPU meant buying machines with disks included and copying data onto them.

The cloud split them:

```
   COMPUTE (rented by the second, switched off at night)
   ┌───────────┐   ┌───────────┐   ┌───────────┐
   │ Finance   │   │ Marketing │   │ Night ETL │
   │ 8 nodes   │   │ 2 nodes   │   │ 32 nodes  │
   └─────┬─────┘   └─────┬─────┘   └─────┬─────┘
         └───────────────┼───────────────┘
   ┌─────────────────────▼─────────────────────┐
   │      One shared copy of the data          │
   │  S3 · Colossus · OneLake: cheap, durable  │
   └───────────────────────────────────────────┘
   STORAGE (paid per GB per month)
```

The storage at the bottom is the cloud's object storage from Session 8. The engines on top hold no permanent data: they read what they need, cache it on fast local disks, and can disappear. Three consequences:

- **Scale each side alone.** Ten times more data doesn't force you to buy ten times more CPUs.
- **Compute can go to zero.** Nobody querying at 3 a.m.? You pay only for storage.
- **Many teams, one truth.** Each team gets its own engine on the same copy, so nobody waits and nobody works on a stale export.

Three of the four tricks are about reading less. Hence today's slogan: **read less, pay less.**

### Shaping the data: the star schema

The classic layout, from Ralph Kimball in the 1990s, is still the default:

```
              dim_date
          (day, week, holiday,
            hurricane_flag)
                  │
 dim_store ── fact_sales ── dim_product
 (city,      (date_id, store_id,   (name, brand,
  region,     product_id,           flavour,
  size)       customer_id,          category)
              qty, amount)
                  │
             dim_customer
        (segment, age band, loyalty)
```

- **Fact table:** one row per event (one line on a receipt). Numbers to add up, plus keys. Huge and narrow: billions of rows.
- **Dimension tables:** the words you filter and group by. Small and wide.

The Pop-Tarts question in this shape:

```sql
SELECT p.flavour, SUM(f.qty)
FROM fact_sales f
JOIN dim_product p USING (product_id)
JOIN dim_date d USING (date_id)
WHERE d.hurricane_flag
GROUP BY p.flavour;
```

Every BI tool (Power BI, Looker, Tableau) generates this kind of SQL. It suits a warehouse well: the fact table is scanned by column, and the small dimensions can be copied to every worker so the joins need no shuffle.

**ELT, not ETL.** Data used to be cleaned on a separate server before loading (extract, transform, load). Warehouses are now powerful enough to load raw data first and transform it inside with SQL (extract, load, transform). A popular tool for that step is **dbt**.

### Almost, but not quite: a huge PostgreSQL

*Is a PostgreSQL instance on RDS with 512 GB of RAM a data warehouse?*

| What it has | What it lacks |
| --- | --- |
| SQL, joins, window functions | Row storage: reads every column |
| Room for a star schema | One machine: it scales up, never out |
| Fine for a few hundred GB | Storage and compute welded together |
| Managed backups (Session 10) | Reports compete with the shop |

**Verdict: no.** It's a large OLTP database being used for analytics. It's a fine starting point for a small company until the data or the number of analysts grows. A warehouse needs at least three of the four tricks. (PostgreSQL extensions that add columnar storage move it closer, which is exactly why this is a *near* miss.)

### How we got here

| Year | Event |
| --- | --- |
| 1979 | Teradata founded: warehouses on special hardware |
| 1992 | Bill Inmon defines the "data warehouse" |
| 2004 | Walmart: 460 TB, the Pop-Tarts query |
| 2010 | Google publishes the Dremel paper; BigQuery announced |
| 2012 | Amazon Redshift announced (generally available early 2013) |
| 2015 | Snowflake generally available: storage and compute fully split |
| 2016 | Azure SQL Data Warehouse generally available; renamed Synapse in 2019 |
| 2023 | Microsoft Fabric generally available: a warehouse on an open lake |

The direction is one way: **less hardware to own, fewer knobs to turn, more open file formats.**

---

## Stop 2. Amazon Redshift: the cluster that learned to go serverless

The oldest of the three cloud warehouses and for years the market leader.

### Architecture

```
          SQL client · BI tool
                  │
            ┌─────▼──────┐
            │ Leader node│  parses, plans, merges results
            └─────┬──────┘
      ┌───────────┼───────────┐
 ┌────▼───┐  ┌────▼───┐  ┌────▼───┐
 │Compute │  │Compute │  │Compute │  slices + SSD cache
 │ node   │  │ node   │  │ node   │
 └────┬───┘  └────┬───┘  └────┬───┘
      └───────────┼───────────┘
   ┌──────────────▼───────────────┐
   │   Redshift Managed Storage   │  columnar blocks in Amazon S3
   └──────────────────────────────┘
```

- **Leader node:** the coordinator from trick 3. Your SQL arrives here.
- **Compute nodes** are split into **slices**. Each slice owns part of every table and works in parallel.
- **Managed storage** (since the RA3 generation) lives in S3, with hot data cached on local SSD. That's trick 4: resize compute without moving data, and pay for storage separately.
- **SQL dialect:** descends from PostgreSQL. Not identical, but most of what you know works.

### How you pay

| | **Provisioned cluster** | **Serverless** |
| --- | --- | --- |
| **Price (US list, Dec 2026)** | from $0.543 per node-hour | from $1.50 per hour (4 RPU base) |
| **You choose** | Node type and count | Base capacity in RPUs (16 GB memory each) |
| **Billing** | Per node-hour while the cluster exists | Per second, only while queries run, 60-second minimum per query |
| **Save money by** | Pausing at night; 1- or 3-year reserved nodes | Capping RPU-hours per day or month |
| **Best for** | Steady load, e.g. dashboards 8:00–18:00 every day | Spiky or unpredictable load, dev environments |

**New in 2026: RG nodes** on Graviton (Amazon's ARM processors), now recommended for new clusters. AWS claims up to 2.2× faster than RA3 for warehouse workloads, 30% cheaper per vCPU, and no per-TB fee for querying S3. Treat vendor benchmarks with care, but the direction is clear.

Prices in Frankfurt (the AWS region usually used from Poland) are higher. Always check the [AWS Pricing Calculator](https://calculator.aws/).

### The decision you make: distribution and sort keys

Where should each row physically live? This is how Redshift lets you avoid the shuffle.

| Style | What it does | Use it for |
| --- | --- | --- |
| **KEY** | Rows with the same value go to the same slice. Join two tables on that column and nothing moves. | Large tables joined on the same column |
| **ALL** | A full copy on every node | Small dimension tables |
| **EVEN** | Round-robin: a fair spread, but joins need a shuffle | Tables with no obvious join key |
| **AUTO** (default) | Redshift watches your queries and picks for you | Most new projects |

```sql
CREATE TABLE fact_sales (
  sale_id    BIGINT,
  store_id   INT,
  product_id INT,
  sale_date  DATE,
  amount     DECIMAL(10,2)
)
DISTSTYLE KEY DISTKEY (product_id)
SORTKEY (sale_date);
```

The **sort key** keeps rows in date order so zone maps can skip blocks (trick 2).

**Watch out for skew.** Pick a distribution key with many different, evenly spread values. If one megastore has half of all sales and you distribute by `store_id`, one slice gets half the work and every other slice waits for it.

### Data in, answers out

- **COPY from S3.** The workhorse. Every slice loads its share of the files at once, so split big loads into many files (at least one per slice). *Auto-copy* can watch a bucket and load new files as they arrive.

  ```sql
  COPY fact_sales
  FROM 's3://sgh-dwh/sales/2026/'
  IAM_ROLE DEFAULT
  FORMAT AS PARQUET;
  ```

- **Zero-ETL.** Aurora or RDS (Session 10) replicate into Redshift in near real time, with no pipeline to write. This is the Walmart pattern done right: the shop keeps running on its operational database, and analysts get a fresh copy without slowing down the tills.
- **Query the lake.** Read Parquet and Apache Iceberg files in S3 without loading them. On RA3 this is **Redshift Spectrum** (extra fee per TB scanned); on RG it's built in.
- **Redshift ML.** Train a model with `CREATE MODEL` in SQL; SageMaker does the work behind the scenes.

### The serverless neighbour: Amazon Athena

Athena is SQL straight on S3, with no warehouse at all.

- **Nothing to run.** Your files sit in S3, the table definitions sit in the **Glue Data Catalog**, and you write SQL in the console. No cluster, no loading, nothing to switch off.
- **$5 per TB scanned**, rounded up to the MB, with a 10 MB minimum per query. For steady load you can reserve capacity instead at **$0.30 per DPU-hour** and stop paying per byte.
- **Reading less is your job.** AWS's own pricing example: one column from 3 TB of CSV means reading the whole file, **$15**. The same data as compressed Parquet in a four-column table means the query reads a quarter of a terabyte: **$1.25**. Twelve times cheaper, same answer.

```sql
-- Parquet files in s3://sgh-dwh/sales/, partitioned by year and month
SELECT store_id, SUM(amount) AS revenue
FROM   sales_lake
WHERE  year = '2026' AND month = '08'   -- reads one folder, not five years
GROUP  BY store_id;
```

**New on 1 December 2026:** Athena powered by **DuckDB**, in preview. AWS claims up to 2× faster than the current engine and up to 50% cheaper on queries over 100 GB, billed per DPU-hour rather than per TB scanned. It's a preview, so treat these as AWS's claims.

**Athena or Redshift?** Occasional questions over a data lake, logs, exploring files before deciding to load them: Athena. Dashboards hitting the same tables all day, heavy joins, many users: a warehouse such as Redshift.

---

## Stop 3. Google BigQuery: no cluster at all

Redshift started as a cluster and learned to be serverless. BigQuery was serverless from day one. There's no cluster to create, no node type, nothing to pause. That changes how you pay, and how you pay changes how you should write SQL.

### What's under the hood

| Component | What it does |
| --- | --- |
| **Dremel** (query engine) | Splits each query into stages that run on **slots**: virtual CPUs borrowed from a huge shared pool for a few seconds |
| **Jupiter** (data-centre network) | Petabit-scale, fast enough to make the shuffle cheap |
| **Colossus** (storage) | Tables in **Capacitor**, Google's columnar format, compressed and replicated across zones |
| **Borg** (scheduler, ancestor of Kubernetes) | Hands slots to your query for seconds, then to someone else's |

**You manage** projects, datasets, tables, permissions and SQL. **You never see** nodes, disks, indexes, vacuuming or distribution keys.

**The surprise:** there is no `DISTKEY` to choose. Jupiter moves data so fast that Google decides where rows go and fixes bad placement on the fly.

### How you pay

| | **On-demand** (default) | **Capacity: editions** |
| --- | --- | --- |
| **You pay for** | Bytes your query reads | Slot-hours (compute time) |
| **Price (US list, Dec 2026)** | $6.25 per TiB; first 1 TiB per month free | Standard $0.04 · Enterprise $0.06 · Enterprise Plus $0.10 per slot-hour |
| **What matters** | Bytes. Time and machines don't. | Time. Bytes don't. |
| **Details** | Up to about 2,000 slots per project, shared by your queries | Autoscaling, billed per second, 1-minute minimum; 1- or 3-year commitments cut the price |

**Storage is separate:** about $0.02 per GiB per month, half that for tables or partitions untouched for 90 days. The first 10 GiB are free.

On-demand turns Stop 1 into dollars. Select fewer columns, read fewer bytes. Filter on the partition column, read fewer bytes. Read less, pay less, literally.

Prices in Warsaw (europe-central2) differ: see [cloud.google.com/bigquery/pricing](https://cloud.google.com/bigquery/pricing).

### Exercise: predict the bill before you press Run

Table `sales`: 3 TiB, five years of data, 40 columns of similar size, partitioned by `sale_date`. On-demand pricing, $6.25 per TiB. For each query, estimate bytes read and cost.

```sql
-- A
SELECT * FROM sales LIMIT 10;

-- B
SELECT store_id, SUM(amount) FROM sales GROUP BY 1;

-- C
SELECT store_id, SUM(amount) FROM sales
WHERE sale_date = '2026-11-30' GROUP BY 1;
```

<details>
<summary><b>A.</b> SELECT * with LIMIT 10</summary>

**3 TiB → $18.75.** `LIMIT` only cuts the output; the engine still reads every column of every row to produce it. If you just want to look at the data, use the free **Preview** tab in the console.
</details>

<details>
<summary><b>B.</b> Two columns, whole table</summary>

2 of 40 columns → one-twentieth of the table → **about 150 GiB → about $0.94.**
</details>

<details>
<summary><b>C.</b> Two columns, one day</summary>

One day out of about 1,826 → **about 85 MiB → about $0.0005.** (Strictly, BigQuery charges a minimum of 10 MB per table, so it's still practically zero.)
</details>

<details>
<summary><b>A ÷ C</b></summary>

**About 36,000×.** Same table, same engine, same answer to the business question. The only difference is how the query was written.
</details>

### The live demo: repeat it yourself

You need only a Google account: the **BigQuery sandbox** needs no credit card and gives you 10 GB of storage and 1 TB of queries a month for free. Tables you create expire after 60 days.

1. Open [console.cloud.google.com/bigquery](https://console.cloud.google.com/bigquery), accept the sandbox, and in Explorer add and star the project `bigquery-public-data`.
2. Open the dataset `thelook_ecommerce` (a fictional online clothes shop). Spot the star: `order_items` is the fact table; `products`, `users` and `distribution_centers` are dimensions.
3. Paste the query below. **Before running it**, read the estimate at the top right of the editor: "This query will process … when run." That's a free dry run based on metadata only.

   ```sql
   -- revenue by category
   SELECT p.category,
     ROUND(SUM(oi.sale_price)) AS revenue
   FROM `bigquery-public-data.thelook_ecommerce.order_items` AS oi
   JOIN `bigquery-public-data.thelook_ecommerce.products` AS p
     ON oi.product_id = p.id
   WHERE oi.status = 'Complete'
   GROUP BY p.category
   ORDER BY revenue DESC
   LIMIT 10;
   ```

4. Add a column (for example `p.brand`) to `SELECT` and `GROUP BY` and watch the estimate rise. Remove it and watch it fall. That's columnar storage you can see.
5. Run it, then open **Execution details**: the stages (read, join, aggregate), the **slot time** (CPU time of all workers together, often far more than the elapsed time, which is trick 3), and the shuffle between stages.
6. In a new tab, write `SELECT * FROM` a large partitioned public table such as `bigquery-public-data.wikipedia.pageviews_2024` **without running it**. Look at the estimate, or the error: the table requires a filter on its partition column (`require_partition_filter`), so BigQuery refuses to scan everything. Add `WHERE DATE(datehour) = '2024-11-30'` and watch the estimate shrink. That safety switch protects you from query A.

### Beyond SQL reports

- **BigQuery ML.** Train and use models with SQL (regression, classification, forecasting), or call Gemini on rows. The data never leaves the warehouse, which matters for security and GDPR.

  ```sql
  CREATE MODEL shop.churn
  OPTIONS (model_type = 'logistic_reg',
           input_label_cols = ['churned']) AS
  SELECT orders_90d, avg_basket, days_since_last, churned
  FROM shop.customer_features;

  SELECT * FROM ML.PREDICT(MODEL shop.churn,
                           TABLE shop.customers_today);
  ```

- **Open lakehouse.** Managed Apache Iceberg tables, generally available since April 2026. BigLake is now called **Google Cloud Lakehouse**.
- **Agents and Gemini.** Natural language to SQL, data agents, Connected Sheets for people who live in spreadsheets. Note that an agent still pays per byte: a careless agent writing `SELECT *` is still query A.

Redshift ML and Fabric offer the same ideas in their own way.

---

## Stop 4. Azure: from Synapse to Microsoft Fabric

Microsoft is in the middle of a transition, so two generations run side by side: a classic MPP pool you size yourself, and its successor built on an open lake. Many Polish banks and insurers run on Microsoft, so you may well meet both.

### One engine, four names in seven years

| Year | Name | What it was |
| --- | --- | --- |
| 2016 | Azure SQL Data Warehouse | An MPP version of SQL Server, sold as PaaS |
| 2019 | Azure Synapse Analytics | Renamed "dedicated SQL pool", joined by serverless SQL and Spark |
| 2023 | Synapse Data Warehouse in Microsoft Fabric | The launch name inside Fabric |
| Today | Fabric Data Warehouse | Microsoft's way forward, with a Migration Assistant for Synapse pools |

**Lesson: follow the engine, not the brand.** Underneath all four names is distributed T-SQL on columnar storage, and the four tricks still apply. AWS and Google rename things too (BigLake became Google Cloud Lakehouse).

### Synapse dedicated SQL pool: MPP you size in DWUs

- **60 distributions.** Every table is cut into exactly 60 pieces, spread over the compute nodes you pay for. Scaling moves the 60 pieces across more or fewer nodes.
- **DWU sizes** (data warehouse units: a bundle of CPU, memory and I/O) from DW100c to DW30000c. Scale up for month-end, down afterwards, and **pause at night** to stop paying for compute. A forgotten, unpaused pool is a classic expensive mistake.
- **Clustered columnstore index** by default: columns, compression, segment elimination (tricks 1 and 2).

```sql
CREATE TABLE dbo.FactSales
WITH (
  DISTRIBUTION = HASH(ProductId),
  CLUSTERED COLUMNSTORE INDEX
)
AS SELECT * FROM stg.Sales;
```

Does it look familiar? It's the same problem as in Redshift, with different words:

| Synapse | Redshift |
| --- | --- |
| `HASH` | `KEY` |
| `REPLICATE` | `ALL` |
| `ROUND_ROBIN` | `EVEN` |

**Serverless SQL pool:** no pool to size at all. T-SQL over Parquet or CSV files in Azure Data Lake, billed per TB processed. It's Azure's answer to BigQuery on-demand and good for exploring a lake.

### Fabric Warehouse: the same T-SQL on an open lake

```
 ┌───────────┐  ┌──────────────┐  ┌──────────┐
 │ Warehouse │  │  Lakehouse   │  │ Power BI │
 │  T-SQL    │  │ Spark, Python│  │ reports  │
 └─────┬─────┘  └──────┬───────┘  └────┬─────┘
       └───────────────┼───────────────┘
 ┌─────────────────────▼─────────────────────┐
 │ OneLake: one copy of the data as          │
 │ Delta Parquet files                       │
 └───────────────────────────────────────────┘
   Shortcuts point at ADLS, S3 or GCS without copying
```

It's trick 4 again. All the engines read the same single copy; there are no exports between them.

- **No distribution keys** to choose. The engine places data itself and scales online, without pausing queries: a move towards the BigQuery style.
- **Capacity, not servers.** One **F-SKU** (F2 to F2048) feeds every Fabric workload. About **$0.18 per capacity unit per hour** in a typical US region, so an F2 costs about $0.36/h. Pause it when idle; reservations give a discount. Check prices for Poland Central.
- **Open format.** Tables are **Delta Parquet** (Parquet plus a transaction log), so Spark or another engine can read the warehouse's data directly. No lock-in at the file level.

---

## Stop 5. Choosing well

Now switch hats: you're no longer the analyst writing queries, you're the person telling the board which warehouse to buy and what the bill will look like.

### Side by side

| | **Amazon Redshift** | **Google BigQuery** | **Azure Synapse / Fabric** |
| --- | --- | --- | --- |
| **Compute** | Cluster of nodes, or serverless RPUs | Always serverless: slots per query | Dedicated pool (DWU) or Fabric capacity (F-SKU) |
| **You pay compute per** | Node-hour or RPU-hour | TiB read, or slot-hour | DWU-hour or CU-hour; serverless pool per TB |
| **Storage** | Managed storage on S3 | Colossus, Capacitor format | OneLake, Delta Parquet (Fabric) |
| **Tuning you do** | Distribution and sort keys, or AUTO | Partitioning and clustering | Synapse: distribution, indexes. Fabric: very little |
| **SQL dialect** | PostgreSQL-flavoured | GoogleSQL | T-SQL |
| **Best friends** | S3, Aurora / RDS, SageMaker | GCS, Looker, Vertex AI, Sheets | Power BI, Excel, Microsoft 365 |

Three rows matter most:

- **What you pay compute for.** "Rent an engine by the hour" (Redshift, Synapse, Fabric) versus "pay per byte read" (BigQuery on-demand). With rented capacity, a badly written query is **slow** but the bill doesn't change; your colleagues pay by waiting. With pay-per-byte, a bad query **costs money** directly, but nobody waits. Know which failure you're exposed to.
- **Tuning.** Redshift and Synapse ask where rows live; BigQuery asks how to read less; Fabric asks very little.
- **Best friends.** This decides more purchases than any benchmark. The warehouse usually follows the cloud you already live in, and that's rational: moving data between clouds costs money and time.

### One month, one workload, four bills (illustrative)

400 queries a day for 30 days. Thanks to partitioning, each query reads about 5 GiB, roughly 59 TiB a month. Compute only; storage is extra.

| Setup | Calculation | ≈ Monthly compute |
| --- | --- | --- |
| BigQuery on-demand, partitioned | (59 − 1 free) TiB × $6.25 | **$360** |
| Fabric F8, 12 h a day, paused at night | 8 CU × $0.18 × 12 h × 30 days | **$520** |
| Redshift Serverless, 8 RPU busy 6 h a day | 8 RPU × $0.375 × 6 h × 30 days | **$540** |
| BigQuery on-demand, **no partitions** (200 GiB per query) | ≈ 2,344 TiB × $6.25 | **$14,600** |

*US list prices, December 2026. Real bills need the vendors' calculators.*

The first three are close; change the assumptions a little (more hours, a reservation, a commitment) and the ranking flips. Don't trust anyone who says one vendor is always cheapest. The fourth row is the point:

> The difference between vendors is **tens of percent**. The difference between good and bad table design is **tens of times**. Read less, pay less beats picking the right logo.

### Almost, but not quite: is a data lake a warehouse?

*Parquet files in S3 plus a SQL engine (Athena, Synapse serverless, BigQuery external tables): is that a warehouse?*

| A plain data lake has | But it lacks |
| --- | --- |
| Very cheap storage | Safe updates and deletes (try deleting one person's data for GDPR) |
| Any format, any size | Transactions: readers can see half-written files |
| SQL through Athena, Synapse serverless, BigQuery external tables | Schema rules and fast metadata |

**A lakehouse adds them.** An open table format, **Apache Iceberg** or **Delta Lake**, puts a transaction log over the files: updates, deletes, transactions, time travel and schema evolution.

**Verdict:** a plain lake, no. A lakehouse, almost yes. And all three vendors are converging on it: Redshift reads Iceberg, BigQuery manages Iceberg tables, Fabric stores everything as Delta. Data in an open format is also easier to move if you ever change vendor.

### Four classic traps, and the defence

| Trap | What happens | Defence |
| --- | --- | --- |
| **`SELECT *` on pay-per-byte** | Query A: you pay for every column of every row | Preview instead of `LIMIT`, name your columns, require a partition filter, set "maximum bytes billed" |
| **Compute left running** | A Synapse pool, Fabric capacity or test cluster left on over a long weekend | Pause schedules, an RPU-hour cap on Redshift Serverless, budget alerts in every account (more in Session 14) |
| **Skewed distribution key** | One hot value sends half the rows to one slice and everyone waits for it | High-cardinality, evenly spread keys, or AUTO |
| **Row-by-row inserts** | A column store rewrites blocks for every tiny insert | Batch loads (COPY, load jobs), or zero-ETL and streaming ingestion |

### Exercise in pairs: Koszyk.pl needs a warehouse

**The company (fictional):** a Polish online grocer, everything already on AWS. Orders in Aurora PostgreSQL, 5 TB of history. 30 analysts working 9:00–17:00. Marketing wants a churn model. The CFO wants a predictable monthly bill. Customer data must stay in the EU.

Answer before opening the hints. There's no single right answer: the grade is in the "because".

<details>
<summary><b>1.</b> Which warehouse, and which pricing model? Defend it in one sentence.</summary>

Redshift, because the company already lives in AWS and moving data between clouds costs money. Given "predictable bill" and office-hours load: a provisioned RG cluster with reserved nodes, or Serverless with a monthly RPU-hour cap. Either is defensible with a reason.
</details>

<details>
<summary><b>2.</b> How do orders get from Aurora into the warehouse without slowing down the shop?</summary>

A zero-ETL integration from Aurora into Redshift: near real time, no pipeline to maintain, and analysts never query the shop's database. That's the Walmart lesson from the start of the session.
</details>

<details>
<summary><b>3.</b> Which trap would you guard against first, and how?</summary>

Any trap with a good defence works. For the CFO, "compute left running": an RPU-hour cap and budget alerts. Or skew, if you chose provisioned with `KEY` distribution.
</details>

<details>
<summary><b>4.</b> What would make you pick a different cloud's warehouse instead?</summary>

For example, moving to Google Workspace and Looker, or wanting pure pay-per-query for very spiky use: BigQuery. Being a Microsoft shop living in Power BI: Fabric. On EU data, all three have EU regions (Frankfurt for AWS, Warsaw for Google, Poland Central for Azure); check which services each region offers.
</details>

---

## One idea, three forms

1. **Statement.** Read less, pay less. Four tricks make it work: columns, compression and skipping, many machines, and storage separate from compute.
2. **Diagram.**

   ```
   Columns ──► Compress & skip ──► Many machines ──► Storage ≠ compute
   read only      smaller blocks,      split the scan,     one copy of the data,
   what the       most never opened    avoid the shuffle   engines that switch off
   query names
   ```

3. **Analogy.** A shop is arranged for the customer at the till: one item at a time, fast and friendly. That's last week's OLTP database. A **warehouse** is arranged for the forklift that empties a whole aisle at once. Redshift, BigQuery and Fabric are three brands of forklift. Learn how a forklift works and you can drive any of them.

**Back to Walmart.** In 2004 the Pop-Tarts query needed a mainframe in Arkansas. Today the same four tricks are a service you rent by the second, and the skill that matters most is no longer owning the hardware but writing the query that reads as little as possible.

---

## Next week: NoSQL databases

A warehouse answers "what happened over five years?" in seconds. Now think of a shopping cart on Black Friday: it must answer in five milliseconds, for a million users at once, and it never needs a join across five years. Neither the warehouse nor the relational database is the right tool.

Session 12 covers **Amazon DynamoDB, Azure Cosmos DB, Firestore and Bigtable**: databases that give up joins on purpose to get that speed and scale.

---

## Glossary

| Term | Meaning |
| --- | --- |
| **Data warehouse** | A central, historical copy of the business, built for reading and analysis, fed from operational systems |
| **OLTP** | Online transaction processing: many small reads and writes recording what happens now |
| **OLAP** | Online analytical processing: few large reads over history to understand what happened |
| **Row store / column store** | Storage that keeps whole rows together, versus each column in its own blocks |
| **Run-length / dictionary encoding** | Compression that stores repeated values once with a count, or replaces values with small codes |
| **Zone map / block skipping** | Min and max values kept per block so the engine can skip blocks that can't match a filter |
| **Partitioning** | Splitting a table by a column (usually a date) so queries can read only the relevant part |
| **Clustering** | Sorting data within partitions so filters skip more blocks (BigQuery) |
| **MPP** | Massively parallel processing: one query split across many machines |
| **Coordinator / leader node** | The component that plans a query, hands out work and merges results |
| **Slice** | In Redshift, a share of a compute node's CPU and memory that owns part of every table |
| **Shuffle** | Moving rows between workers over the network so they can be joined or grouped |
| **Separation of storage and compute** | One shared copy of the data in object storage, with independent engines that can scale or stop |
| **Star schema** | A fact table in the middle, joined to small dimension tables around it |
| **Fact table / dimension table** | One row per event with numbers and keys / descriptive attributes to filter and group by |
| **ELT** | Extract, load, transform: load raw data first, transform it inside the warehouse with SQL |
| **dbt** | A popular tool for the "transform" step of ELT, in which each transformation is a SQL model |
| **Distribution key (DISTKEY)** | The column that decides which slice a row lands on (Redshift `KEY`, Synapse `HASH`) |
| **Sort key** | The column that sets the order rows are stored in, enabling block skipping (Redshift) |
| **Skew** | Uneven distribution, where one worker gets far more rows than the others |
| **RA3 / RG** | Redshift node generations; RA3 introduced managed storage on S3, RG (2026) runs on Graviton |
| **RPU** | Redshift Processing Unit: the capacity unit of Redshift Serverless (16 GB of memory each) |
| **Zero-ETL** | Near-real-time replication from an operational database (Aurora, RDS) into a warehouse, with no pipeline |
| **Redshift Spectrum** | Querying files in S3 directly from Redshift (RA3) |
| **Amazon Athena** | Serverless SQL over files in S3, billed per TB scanned or per DPU-hour |
| **Glue Data Catalog** | AWS's catalogue of table definitions over files in S3 |
| **DPU** | Data Processing Unit: the capacity unit for Athena's reserved and DuckDB-based compute |
| **Slot** | A virtual CPU with memory that BigQuery uses to run query stages |
| **Dremel / Colossus / Jupiter / Borg** | BigQuery's query engine, storage, network and scheduler |
| **Capacitor** | BigQuery's columnar storage format |
| **On-demand pricing** | Paying per byte read (BigQuery, Athena, Synapse serverless) |
| **Editions / capacity pricing** | Paying for slot-hours or capacity units instead of bytes |
| **Dry run** | Estimating bytes a query will read without running it (free in BigQuery) |
| **require_partition_filter** | A BigQuery table setting that rejects queries without a filter on the partition column |
| **Maximum bytes billed** | A BigQuery limit that makes a too-expensive query fail instead of run |
| **Dedicated SQL pool** | Synapse's provisioned MPP warehouse, cut into 60 distributions |
| **DWU** | Data warehouse unit: Synapse's bundled measure of CPU, memory and I/O |
| **Clustered columnstore index** | SQL Server's (and Synapse's) columnar storage with compression |
| **Serverless SQL pool** | Synapse's pay-per-TB SQL over files in Azure Data Lake |
| **Microsoft Fabric / OneLake** | Microsoft's analytics platform and its single shared storage layer |
| **F-SKU / capacity unit (CU)** | The size and billing unit of Fabric capacity |
| **Shortcut** | A OneLake pointer to data in ADLS, S3 or GCS, queried without copying |
| **Parquet** | An open columnar file format |
| **Data lake** | Files of any format kept cheaply in object storage |
| **Lakehouse** | A data lake with an open table format that adds transactions, updates and schema rules |
| **Apache Iceberg / Delta Lake** | Open table formats that add a transaction log on top of Parquet files |

---

## Self-check

You should be able to answer each of these in a few sentences without looking at your notes.

1. Why shouldn't Walmart run the hurricane query on the checkout database? Give three reasons.
2. A table has 100 columns and a query uses 3. Roughly what fraction does a row store read, and a column store? Why are single-row inserts slow in a column store?
3. Explain block skipping. What are the names for it in Redshift, BigQuery and Synapse / Fabric?
4. What is the shuffle, and how do Redshift and BigQuery each deal with it?
5. Name three consequences of separating storage from compute.
6. Draw a star schema for a cinema chain's ticket sales. Which is the fact table?
7. Is a large PostgreSQL instance on RDS a data warehouse? Defend your answer.
8. When would you choose Redshift provisioned over Redshift Serverless, and the other way round?
9. Explain `KEY`, `ALL`, `EVEN` and `AUTO`. Which would you use for a 2,000-row store table, and why?
10. When would you use Athena instead of Redshift?
11. On BigQuery on-demand, why does `SELECT * ... LIMIT 10` cost the same as `SELECT *`? Name two ways to protect a project from this mistake.
12. Translate Synapse's `HASH`, `REPLICATE` and `ROUND_ROBIN` into Redshift terms.
13. What changed from Synapse dedicated SQL pool to Fabric Warehouse?
14. With rented capacity a bad query is "slow"; with pay-per-byte it's "expensive". Explain.
15. Why is a plain data lake not a warehouse, and what does a lakehouse add?
16. Your manager asks which vendor is cheapest. What do you answer, and what would you check instead?

<details>
<summary>Answer to question 9</summary>

`KEY` puts rows with the same value of one column on the same slice, so joins on that column stay local. `ALL` copies the whole table to every node. `EVEN` deals rows out round-robin: an even spread, but joins need a shuffle. `AUTO` lets Redshift choose and adjust as tables grow. A 2,000-row store table is a small dimension, so `ALL` (or `AUTO`, which starts with `ALL` for small tables): copying it everywhere costs almost nothing and makes every join with the fact table local.
</details>

<details>
<summary>Answer to question 11</summary>

On-demand bills for bytes **read**, and `LIMIT` only cuts the rows **returned**. To produce any rows, the engine still reads every column of every row, so the bytes read are the same. Protections: preview the table instead of querying it, name the columns you need, set `require_partition_filter` on large tables, and set "maximum bytes billed" on queries or projects so an expensive query fails instead of running.
</details>

<details>
<summary>Answer to question 16</summary>

At a moderate, steady workload the three vendors land within tens of percent of each other, and small changes in assumptions (hours, reservations, commitments) can flip the ranking. Check instead: which cloud the company already lives in (moving data costs money), whether the load is steady or spiky (rented capacity versus pay-per-query), and above all whether tables are partitioned and queries read only what they need, which changes the bill by tens of times.
</details>

---

## Going further

- Amazon Redshift documentation: [docs.aws.amazon.com/redshift](https://docs.aws.amazon.com/redshift/)
- Amazon Athena documentation: [docs.aws.amazon.com/athena](https://docs.aws.amazon.com/athena/) and pricing: [aws.amazon.com/athena/pricing](https://aws.amazon.com/athena/pricing/)
- BigQuery documentation: [cloud.google.com/bigquery/docs](https://cloud.google.com/bigquery/docs) and pricing: [cloud.google.com/bigquery/pricing](https://cloud.google.com/bigquery/pricing)
- BigQuery sandbox: [cloud.google.com/bigquery/docs/sandbox](https://cloud.google.com/bigquery/docs/sandbox)
- Azure Synapse Analytics documentation: [learn.microsoft.com/azure/synapse-analytics](https://learn.microsoft.com/azure/synapse-analytics/)
- Microsoft Fabric Data Warehouse documentation: [learn.microsoft.com/fabric/data-warehouse](https://learn.microsoft.com/fabric/data-warehouse/)
- S. Melnik et al., "Dremel: Interactive Analysis of Web-Scale Datasets", VLDB 2010
- R. Kimball and M. Ross, *The Data Warehouse Toolkit* (the classic book on star schemas)
