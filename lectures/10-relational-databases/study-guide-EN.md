# Relational databases as a service: the same database, someone else on call at 2 a.m.

**Cloud Computing · SGH Warsaw School of Economics · Michał Gołda**

Study notes for Session 10. Read them after class to review, or before class if you want to get more out of the live demo. Each section matches one stop in the lecture, in the same order.

---

## What you should be able to do after this session

1. Explain what **database as a service** (DBaaS, a kind of PaaS) means, and say exactly which jobs move from you to the cloud provider.
2. Connect it to the "VM versus managed service" shift from Session 4, and see it as the same shift applied one layer lower.
3. Compare **Amazon RDS**, **Azure SQL Database** and **Google Cloud SQL** on engines, high availability and pricing.
4. Use **RPO** and **RTO** to match a failure to the mechanism that protects you from it.
5. Say what a managed service does **not** take off your plate: schema, queries, access, security settings and cost, in the light of the Shared Responsibility Model from Session 1.

The self-check at the end lets you test yourself on all five.

---

## A story to start: Pixar, 1998

Pixar is deep into production of *Toy Story 2*. Everything the film is, every character, set and shot, lives as files on a server.

One day an animator notices that Woody's hat has disappeared from the screen. Then Woody goes. Then the set. The systems team is called over and they watch the folders shrink in real time. Someone had run

```bash
/bin/rm -r -f *
```

in the wrong directory, which means "delete everything below here, don't ask, don't stop". By the time they pulled the plug, about **90%** of the film's files were gone.

Pixar of course had backups. They went to them and found the backups had been **failing quietly for about a month**. Nobody had noticed, because nobody had tried to restore anything. The last full backup that might work was about **two months old**.

The film was saved by luck. Galyn Susman, the supervising technical director, had recently had a baby and was working from home, so she had been copying the film to a computer at her house. That one machine held a good copy. It was driven to the studio, very carefully, and the team spent days putting the film back together by hand.

> **Think about it before reading on:** have you ever tested *restoring* a backup? Not making one, restoring one. Almost nobody has.

The lesson: **a backup is not a feature you switch on. It is a process that has to work on the worst day, when people are tired and scared.** This session is about services where a large provider runs that process for you and tests it every day. Keep Woody's hat in mind. We come back to it at the end.

*Sources: Oren Jacob and Galyn Susman, "Studio Stories", Toy Story 2 Blu-ray; The Next Web, "How Pixar's Toy Story 2 was deleted twice" (2012).*

---

## 1. The idea: where is the line?

Imagine you run PostgreSQL yourself on a server. What do you do all week?

| Still yours | The provider takes over |
| --- | --- |
| Schema design: tables, keys, indexes | The database server's operating system |
| SQL queries and application logic | Installing and patching the database engine |
| Query performance tuning | Automated backups |
| Deciding what to scale and when | Failover and replication |
| The data itself: who can access it and how sensitive it is | Monitoring the infrastructure and the disks |

Everything in the right-hand column is what a **managed relational database** takes away. That is what you pay for.

The left-hand column doesn't shrink when you move to the cloud. You still design the schema, write the queries, tune them when they get slow, and decide how big the database should be. The data, including who may see it and how it's classified, stays your responsibility, legally and in practice.

> **The one sentence to remember:** the provider runs the machine, you run the meaning.

### You've seen this before: Session 4

In Session 4 we compared a bare virtual machine running your application with a managed application platform. On the VM you did everything: the OS, patches, scaling, keeping it alive. On the platform, the provider took over those chores and you only deployed code.

Today is the same move, one layer down:

| | Do it yourself | Managed service |
| --- | --- | --- |
| **Session 4: application server** | A VM: you install, patch and monitor it | An application PaaS: the provider handles the OS, scaling and availability |
| **Session 10: database** | PostgreSQL / MySQL / SQL Server installed on a VM: you patch it, back it up and set up failover | RDS / Azure SQL Database / Cloud SQL: the provider does exactly those jobs |

Product names change every couple of years. The pattern, *who does the boring operational work*, doesn't. If you understand the pattern you can open any cloud console and know what to ask.

---

## 2. What you actually buy: five things in the box

This is the first way of looking at the idea: as a shopping list.

| Feature | What it gives you |
| --- | --- |
| **Automated backups + PITR** | Point-in-time recovery. The service keeps the transaction log as well as daily backups, so you can restore the database to any second within the retention window, for example one second before someone ran `DELETE` without a `WHERE`. |
| **High availability (HA)** | A standby copy in another **availability zone** (a different building with its own power and network), kept in sync. If the primary dies, the service switches over by itself. |
| **Read replicas** | Read-only copies. Point reports and dashboards at them so the primary keeps its capacity for real transactions. |
| **Automatic patching** | Security fixes to the engine are applied in a maintenance window you choose. |
| **Scaling** | A bigger instance class or another replica in a few clicks or one command, instead of a weekend migrating to a new server. |

### Almost, but not quite: "high availability means my data is backed up"

This is the trap students fall into every year.

High availability keeps a **synchronous** copy. If someone deletes a table, the standby deletes it too, a millisecond later and perfectly. HA protects you from a **dead machine**. Point-in-time recovery protects you from a **dead decision**. You need both, and they are different mechanisms.

### You're not learning a new database

Most managed cloud services make you learn a new product with a new API. This one doesn't. The engines are the ones you already know: **MySQL, PostgreSQL, SQL Server, Oracle, MariaDB**.

Your SQL, drivers, ORMs and tools such as DBeaver or pgAdmin work unchanged. Only the person administering the server changes. Moving an on-premises PostgreSQL database to Amazon RDS for PostgreSQL usually means rewriting **zero lines of application code**. You change the connection string.

Zero lines of code doesn't mean zero work, though. You still plan the migration and the downtime, and you check your extensions, because some less common PostgreSQL extensions aren't supported by every service.

> Not a new database. A new operating model.

---

## 3. The three big providers

### Amazon RDS (AWS)

RDS launched in 2009 and in many ways defined the category.

- **Engines:** MySQL, PostgreSQL, MariaDB, Oracle, SQL Server. You choose one when you create the instance.
- **High availability = Multi-AZ:** a synchronous standby in a second availability zone. On failure RDS points the instance's DNS name at the standby, so your application reconnects to the same address and lands on the new machine. This usually takes a minute or two.
- **Read replicas:** asynchronous, so they can lag slightly, usually by less than a second. They can live in another region.
- **Backups:** retained for up to 35 days, with point-in-time recovery to the second.
- **Aurora:** AWS's own engine. It speaks the MySQL or PostgreSQL protocol, so your application thinks it's talking to Postgres, but the storage underneath is a distributed system spread across three zones. It offers more throughput and faster failover at a higher price.

**Remember:** on AWS, Multi-AZ is something you **switch on**, and you pay for it. It roughly doubles the instance cost.

### Azure SQL Database (Microsoft)

- **Engine:** SQL Server, Microsoft's own. PostgreSQL and MySQL are offered as separate services (Azure Database for PostgreSQL and Azure Database for MySQL).
- **Two purchasing models:**
  - **DTU** (Database Transaction Unit): CPU, memory and I/O bundled into one number. You pick a tier such as "S2" or "P1". Simple, and good for small applications.
  - **vCore:** CPU, memory and storage chosen separately, with discounts for 1- or 3-year reservations and the option to bring your own SQL Server licences. This is closer to the RDS model and is what larger companies usually choose.
- **Elastic pools:** imagine a software company with 200 customers, each with its own database. Most are quiet most of the time, and each one peaks at a different moment. Instead of sizing 200 databases for their peaks, you buy one pool of resources and let them share it.
- **High availability is built in** to every service tier by default. There's nothing to switch on. You can add **zone redundancy** to spread the replicas across availability zones in the region.
- **Backups and point-in-time restore** are on from day one, with no configuration needed.

**Remember:** AWS asks you to opt in to HA. Azure gives it to you and includes it in the tier price.

### Google Cloud SQL

- **Engines:** MySQL, PostgreSQL and SQL Server in one service, with one console, one API and one command-line tool.
- **High availability = regional instance:** a primary in one zone and a synchronous standby in another zone of the same region. When a zone fails, Cloud SQL fails over automatically and the connection address stays the same.
- **Backups:** automated daily backups plus transaction logs, which give you point-in-time recovery.
- **BigQuery integration:** BigQuery can query your Cloud SQL database live (a *federated query*). This leads straight into next week's topic.
- There is a region in Warsaw, **europe-central2**, which is what the class demo used.

### The comparison: three clouds, one operating model

This is the second way of looking at the same idea, as a table. **Read it row by row, not column by column.**

| | AWS | Azure | Google Cloud |
| --- | --- | --- | --- |
| **Service** | Amazon RDS (+ Aurora) | Azure SQL Database | Cloud SQL |
| **Engines** | MySQL, PostgreSQL, MariaDB, Oracle, SQL Server | SQL Server (native engine) | MySQL, PostgreSQL, SQL Server |
| **High availability** | Multi-AZ deployment | Built in; optional zone redundancy | Regional instance with HA |
| **Read scaling** | Read replicas | Elastic pools, read replicas | Read replicas |
| **Pricing** | Per instance (vCPU/RAM) | DTU or vCore | Per instance (vCPU/RAM) |

The names differ, but the HA row describes the same thing every time: a synchronous copy in another zone with automatic failover. If you understand one of these services properly, you understand about 80% of the other two.

---

## 4. Disaster recovery in two numbers: RPO and RTO

Every disaster plan comes down to two questions:

- **RPO (Recovery Point Objective):** how much data can we afford to lose? It's measured in time. "We can lose the last five minutes of orders" is an RPO.
- **RTO (Recovery Time Objective):** how long can we afford to be down? "We must be back within an hour" is an RTO.

Now match each kind of failure to what protects you:

| What fails | What protects you | Data lost (RPO) | Time down (RTO) |
| --- | --- | --- | --- |
| A server or disk dies | Synchronous standby (HA) | Zero | About 1–2 minutes |
| A whole zone goes down | The same HA standby, because it already sits in another zone | Zero | About 1–2 minutes |
| A whole region goes down | A cross-region replica, promoted | Seconds (asynchronous lag) | Minutes to hours |
| Someone runs a bad `DELETE` | Point-in-time recovery | Seconds, because you choose the moment | Minutes to hours (it builds a new instance) |
| The cloud account itself is wiped | Backup copies kept in a different account | Everything since the last copy | Hours to days |

A few points that are easy to miss:

- **Region failure.** The HA standby is in the same region, so it goes down too. A cross-region replica is asynchronous, so you lose whatever hadn't crossed yet. Promoting it is often your own decision and your own runbook, not an automatic switch.
- **The bad `DELETE`.** HA doesn't help, because the standby deletes the rows as well. Only PITR helps, and it restores into a **new instance**, so the restore takes time that depends on the size of the database.
- **The wiped account.** In 2014 an attacker took over the AWS console of a company called **Code Spaces**. Servers, storage and backups were all in the same account, and all were deleted. The company shut down within days. Their backups were real. They were simply in the one place the attacker could reach.

> **The rule:** HA, replicas and backups each protect you from different things, and none of them protects you from everything. Pick the failure you're worried about, then match it to a mechanism.

---

## 5. Exercise: Black Friday can't wait for a database restore

**Scenario.** An online shop stores its orders in a PostgreSQL database. It has to survive the loss of an entire availability zone during Black-Friday-level peak traffic, with almost no data loss.

Try to answer each question yourself before opening the answer.

<details>
<summary><b>1.</b> What configuration would you choose on AWS, Azure and Google Cloud?</summary>

- **AWS:** RDS for PostgreSQL with Multi-AZ, or Aurora PostgreSQL.
- **Azure:** Azure Database for PostgreSQL with zone-redundant high availability. **Watch out:** not Azure SQL Database, which runs SQL Server. This is a nice trap.
- **Google Cloud:** Cloud SQL for PostgreSQL as a regional (HA) instance.
</details>

<details>
<summary><b>2.</b> What handles the automatic failover in each cloud?</summary>

The service itself. In all three there is a synchronous standby in another zone, it is promoted automatically, and the connection endpoint follows the new primary.
</details>

<details>
<summary><b>3.</b> What can still go wrong, even with a fully managed, highly available database?</summary>

- The application doesn't retry and crashes during the 30–60 seconds of failover.
- The connection pool is full of dead connections after the switch.
- Someone deletes data, and HA faithfully replicates the mistake.
- A whole region fails, not just a zone (row three of the RPO/RTO table).
- The instance is too small for Black Friday. It's "healthy", just slow.
</details>

<details>
<summary><b>4.</b> What is still yours to design, even with PaaS?</summary>

Retry logic and connection handling in the application, instance size, indexes, a plan for losing a whole region, and **testing all of it before Black Friday, not during it**.
</details>

---

## 6. The live demo: what you saw, and how to repeat it

The demo used **Google Cloud SQL for PostgreSQL** in the Warsaw region. It had four parts:

1. **Create an HA instance** (a regional instance with a standby in a second zone and PITR switched on).
2. **Force a failover** and watch the application reconnect to the same address after a short break.
3. **Add an index** and watch the same query go from a full table scan to a few milliseconds. The managed service did nothing to make it faster. One line of SQL did.
4. **Run a "mistaken" `DELETE`**, then clone the database to the second before the mistake (PITR) and count the restored orders.

Below is a short version of the demo you can run yourself in **Cloud Shell**. Check the current `gcloud sql` documentation if a flag has changed, and remember that **these resources cost money while they exist.**

```bash
# 1. Create a regional (HA) PostgreSQL instance in Warsaw with PITR enabled
gcloud sql instances create shop-db \
  --database-version=POSTGRES_16 \
  --edition=ENTERPRISE \
  --tier=db-custom-1-3840 \
  --region=europe-central2 \
  --availability-type=REGIONAL \
  --backup-start-time=02:00 \
  --enable-point-in-time-recovery

gcloud sql users set-password postgres --instance=shop-db --prompt-for-password
gcloud sql databases create shop --instance=shop-db

# 2. Connect (opens psql)
gcloud sql connect shop-db --user=postgres --database=shop
```

Inside `psql`, create a test table with a million orders and compare a query before and after adding an index:

```sql
CREATE TABLE orders (
  id          bigserial PRIMARY KEY,
  customer_id int        NOT NULL,
  amount      numeric(10,2),
  created_at  timestamptz DEFAULT now()
);

INSERT INTO orders (customer_id, amount)
SELECT (random() * 100000)::int, round((random() * 500)::numeric, 2)
FROM generate_series(1, 1000000);

-- Before: look for "Seq Scan" and the execution time
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 4242;

CREATE INDEX idx_orders_customer ON orders (customer_id);

-- After: look for "Index Scan" and compare the time
EXPLAIN ANALYZE SELECT * FROM orders WHERE customer_id = 4242;

-- Write down the current time, then make the "mistake"
SELECT now();
DELETE FROM orders WHERE customer_id < 50000;
```

Back in Cloud Shell:

```bash
# 3. Force a failover to the standby in the other zone
gcloud sql instances failover shop-db

# 4. Restore: clone the instance as it was just BEFORE the DELETE (use your own timestamp, in UTC)
gcloud sql instances clone shop-db shop-db-restored \
  --point-in-time='2026-12-10T14:32:10.000Z'

# Connect to the clone and count the orders. You should get 1,000,000 again.
gcloud sql connect shop-db-restored --user=postgres --database=shop
#   SELECT count(*) FROM orders;

# 5. Clean up: delete BOTH instances so you don't keep paying
gcloud sql instances delete shop-db-restored
gcloud sql instances delete shop-db
```

Notice that the restore created a **new instance**. That's why the RTO for a bad `DELETE` is "minutes to hours" and not seconds. Your application would have to be pointed at the new instance, or you would copy the missing rows back yourself.

---

## 7. Managed does not mean zero responsibility

The index demo makes the point: same managed database, same provider, same price, and a query that went from scanning a million rows to a few milliseconds because of one index. Cloud SQL would have happily kept scanning a million rows on every request, and sent you the bill.

Three things stay with you:

| What | Why it's still yours |
| --- | --- |
| **Schema design** | Bad normalisation, missing keys and missing indexes hurt just as much on RDS as on a server under your desk. |
| **Query optimisation** | The provider won't rewrite your slow SQL. The services give hints (Query Insights on Google Cloud, Performance Insights on AWS, automatic tuning recommendations on Azure), but someone still has to understand the query. |
| **Capacity and cost** | Every replica, every bigger instance class and every extra month of backup retention shows up on the invoice. In the cloud nobody stops you from scaling, and that's exactly the danger. |

**Back to Session 1.** The Shared Responsibility Model doesn't disappear with PaaS. The line just moves up. On a VM you owned the operating system and everything above it. With a managed database you own the schema, the queries, the access and the money.

---

## 8. Security: who can actually reach your database?

Access is one of the things still on your side. Think of three locks.

| Lock | What to do | The common mistake |
| --- | --- | --- |
| **Network** | Give the database a private IP inside your VPC (AWS, Google Cloud) or VNet (Azure), so only your application servers can see it. | A public endpoint "just for a quick test" that stays in production. It's usually the first line of a breach report. |
| **Identity** | Let people and services sign in with their cloud identity: IAM database authentication on AWS and Google Cloud, Microsoft Entra on Azure. When someone leaves, you disable one account and their database access goes with it. | One shared admin password in a config file, copied to three laptops and a Slack message. |
| **Encryption** | **At rest:** on by default in Azure SQL Database and Cloud SQL. On RDS it's a setting you choose when you create the instance, and adding it later means a snapshot-and-restore exercise. **In transit:** enforce TLS. **Keys:** managed by the provider, or by you (customer-managed keys). | Leaving TLS optional, so traffic between the application and the database can be read. |

What's **not** on this list is the provider's job: physical security of the data centre, patching the host machines, and isolating you from other customers on the same hardware.

> The provider locks the building. You decide who gets a key, and a key in the wrong hands is your incident, not theirs.

---

## 9. Cost anatomy: the price on the pricing page is not the bill

Prices change every few months, so learn the **structure** of the bill instead:

```
database bill = compute (instance hours)
              + storage (GB per month, plus provisioned IOPS where relevant)
              + backup storage beyond the free allowance
              + network traffic leaving the zone or region
              + licences (SQL Server, Oracle)
```

Four things that surprise people:

| | |
| --- | --- |
| **×2** | **High availability.** On AWS and Google Cloud, the HA standby is billed like a second instance that, on a good day, does nothing but wait. On Azure it's included in the tier price, so it's less visible, but you are still paying for it. |
| **24/7** | **A provisioned instance bills every hour it exists**, whether it's busy or idle. At 3 a.m. with zero queries, the meter is still running. |
| **+1** | **Every read replica is another full instance** on the invoice. Three replicas for a dashboard the board looks at once a week is a real conversation with the finance director. |
| **Licence** | PostgreSQL and MySQL are free engines. SQL Server and Oracle aren't: the licence is either included in the hourly price or brought by you. |

**Where companies really lose money:** usually not in production, which everyone watches. It's the test environment created for a two-week project that nobody switched off for a year.

**A sensible order of operations:** size for today, measure real usage for a few weeks, and only then commit to a 1- or 3-year reservation. Reserve what you know, not what you hope.

Current prices: [Amazon RDS](https://aws.amazon.com/rds/pricing/) · [Azure SQL Database](https://azure.microsoft.com/pricing/details/azure-sql-database/) · [Cloud SQL](https://cloud.google.com/sql/pricing)

---

## 10. Beyond the classic instance

Everything so far has been one database on one primary server, with copies around it. That covers most companies, but there are three situations where it starts to strain, and each has a newer type of service.

| Problem | Service type | Examples | The catch |
| --- | --- | --- | --- |
| **Too idle:** used in office hours, dead at night | Serverless tiers that scale compute with load and can pause when idle | Aurora Serverless v2 (AWS), Azure SQL Database serverless | The first query after a pause waits while the database wakes up. Fine for an internal tool, not for a checkout page. |
| **Too big:** more data than one machine's disks can hold or serve | Compute separated from distributed storage | Azure SQL Hyperscale, Amazon Aurora, AlloyDB for PostgreSQL (Google) | Higher price, and more provider-specific behaviour. |
| **Too global:** one consistent database across continents | Globally distributed SQL | Spanner (Google) | A different engine with its own design rules, not "just PostgreSQL". |

It's the same pattern again. Each step hands the provider one more job: first the machine, then capacity, then storage, then geography. And each step makes it a little harder to leave, because these engines look less and less like the PostgreSQL on your laptop.

---

## One idea, three forms

1. **Statement.** A managed relational database is the same engine you already know. The provider takes over patching, backup and failover, for a fee.
2. **Diagram.**

   ```
   PostgreSQL / MySQL / SQL Server        + provider-run backup,        RDS / Azure SQL Database /
   (the engine you already know)    ───►    patching, failover    ───►  Cloud SQL
   ```

3. **Analogy.** It's like leasing a car with a maintenance plan. You still decide where to drive, how fast, and whether you park somewhere stupid. You're just not the one lying under the engine at 2 a.m.

**Back to Woody's hat.** Pixar's backup had silently failed for a month, and the film was saved by a computer that happened to be in someone's house. With point-in-time recovery run by a provider, and tested by them at scale every day, that day at Pixar would have been a ten-minute restore and an embarrassing email, not a studio-wide emergency and a two-month rollback.

That's what these services contribute. Not new technology, but taking boring, critical work away from tired humans.

> **The provider runs the machine. You run the meaning.**

---

## Next week: cloud data warehouses

Your transactional database will happily handle today's order. Now ask it for five years of sales, by region, by product and by week, compared with last year, and watch what happens to the Black Friday orders while it runs.

Session 11 covers **Amazon Redshift, Azure Synapse Analytics and Google BigQuery**: the same SQL on the surface, and a completely different engine underneath, built to read billions of rows rather than write one.

---

## Glossary

| Term | Meaning |
| --- | --- |
| **DBaaS** | Database as a Service: a managed database where the provider runs the servers, the engine, backups and failover |
| **PaaS** | Platform as a Service: the provider manages everything below your code or data |
| **Managed relational database** | A familiar SQL engine (PostgreSQL, MySQL, SQL Server, Oracle, MariaDB) run for you by a cloud provider |
| **Availability zone (AZ)** | One or more data centres in a region with independent power, cooling and network |
| **Region** | A geographic area containing several availability zones, e.g. europe-central2 (Warsaw) |
| **High availability (HA)** | A synchronous standby in another zone that takes over automatically if the primary fails |
| **Failover** | Switching from a failed primary to the standby |
| **Synchronous / asynchronous replication** | Synchronous: a write is confirmed only when both copies have it (no data loss). Asynchronous: the copy follows slightly behind (possible loss of the last seconds) |
| **Read replica** | A read-only, usually asynchronous copy used to spread read traffic |
| **Point-in-time recovery (PITR)** | Restoring a database to any second within the retention window, using backups plus transaction logs |
| **Transaction log** | The record of every change made to the database, replayed during PITR |
| **RPO** | Recovery Point Objective: how much data, measured in time, you can afford to lose |
| **RTO** | Recovery Time Objective: how long you can afford to be down |
| **Multi-AZ** | AWS's name for an RDS deployment with a synchronous standby in another zone |
| **Aurora** | AWS's MySQL- and PostgreSQL-compatible engine with distributed storage |
| **DTU** | Database Transaction Unit: Azure's bundled measure of CPU, memory and I/O |
| **vCore** | Azure's purchasing model in which CPU, memory and storage are chosen separately |
| **Elastic pool** | An Azure pool of resources shared by many databases with variable load |
| **Regional instance** | Cloud SQL's HA configuration: primary and standby in two zones of one region |
| **Federated query** | A query run in one system (e.g. BigQuery) that reads live data from another (e.g. Cloud SQL) |
| **Maintenance window** | The time slot you choose for the provider to apply patches |
| **Shared Responsibility Model** | The split of security and operational duties between provider and customer |
| **Private IP / public endpoint** | Reachable only from inside your virtual network, or from the internet |
| **IAM / Microsoft Entra authentication** | Signing in to the database with a cloud identity instead of a shared password |
| **Encryption at rest / in transit** | Protecting data stored on disk, and data travelling over the network (TLS) |
| **Customer-managed keys (CMEK)** | Encryption keys controlled by you rather than by the provider |
| **Reservation** | A 1- or 3-year commitment to capacity in exchange for a lower price |
| **Serverless database** | A tier that scales compute automatically and may pause when idle |
| **Hyperscale / AlloyDB / Spanner** | Newer services that separate compute from distributed storage, or spread one database across regions |

---

## Self-check

You should be able to answer each of these in a few sentences without looking at your notes.

1. What five jobs does a managed relational database take over from you? What five things stay with you?
2. In what sense is moving from PostgreSQL on a VM to Cloud SQL "the same shift as Session 4"?
3. Why is high availability not a backup? Which mechanism protects you from a mistaken `DELETE`?
4. How does switching on HA differ between AWS and Azure, both in configuration and in pricing?
5. What is the difference between an RPO and an RTO? Give the RPO and RTO for losing a single zone, and for losing a whole region.
6. A colleague says: "We have Multi-AZ, so a region-wide outage can't hurt us." Correct them.
7. Why did the Code Spaces backups fail to save the company, and what would have helped?
8. You moved to a managed database and a key report got slower. Whose problem is it, and what would you check first?
9. Name the three "locks" on a cloud database and one common mistake for each.
10. Your manager is surprised the database bill is twice what the pricing page suggested. List at least four possible reasons.
11. When would you consider a serverless tier, Hyperscale/Aurora/AlloyDB, or Spanner instead of a classic instance? What do you give up each time?
12. When might you **not** use a managed database and run one yourself on a VM?

<details>
<summary>Answer to question 6</summary>

Multi-AZ keeps the standby in a different **zone of the same region**. If the whole region fails, the standby fails with it. To survive a region outage you need a cross-region replica (or Aurora Global Database), a tested procedure for promoting it, and an application that can switch to the new endpoint. Expect to lose a few seconds of data, because cross-region replication is asynchronous.
</details>

<details>
<summary>Answer to question 12</summary>

When you need superuser access or an extension the service doesn't allow, a very specific engine version, or tuning at the operating-system level, or when, at very large scale, the managed premium costs more than a dedicated team of database administrators. For most companies, most of the time, the managed service is the better deal.
</details>

---

## Going further

- Amazon RDS documentation: [docs.aws.amazon.com/rds](https://docs.aws.amazon.com/rds/)
- Azure SQL Database documentation: [learn.microsoft.com/azure/azure-sql/database](https://learn.microsoft.com/azure/azure-sql/database/)
- Cloud SQL documentation: [cloud.google.com/sql/docs](https://cloud.google.com/sql/docs)
- PostgreSQL `EXPLAIN` explained: [postgresql.org/docs/current/using-explain.html](https://www.postgresql.org/docs/current/using-explain.html)
