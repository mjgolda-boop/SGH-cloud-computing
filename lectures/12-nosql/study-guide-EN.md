# NoSQL databases in the cloud: design for the question, not for the data

**Cloud Computing · SGH Warsaw School of Economics · Michał Gołda**

Study notes for Session 12. Read them after class to review, or before class to get more out of the live demo. Each section follows one stop of the lecture, in the same order.

---

## What you should be able to do after this session

1. Explain **why NoSQL exists**: what it gives up on purpose (joins, ad-hoc queries, sometimes consistency) and what it gets in return.
2. Recognise the **four families** of NoSQL databases (key-value, document, wide-column and graph) and match a problem to one of them.
3. **Design a table from its questions**: choose a partition key and a sort key, add a secondary index for a new question, and spot a hot partition before it happens.
4. **Compare Amazon DynamoDB, Azure Cosmos DB, Google Firestore and Google Bigtable** on data model, consistency and how you pay.

The self-check at the end lets you test yourself on all four.

---

## A story to start: Christmas 2004

It's December 2004. Amazon is already huge, and it runs on large commercial relational databases, the best money can buy. In the busiest weeks of the year the site starts having outages. Werner Vogels, Amazon's CTO, later wrote that several outages at the height of that holiday season could be traced back to scaling commercial technology beyond its limits. In plain words: Amazon had bought the biggest database server there was, and it wasn't big enough.

The service that suffered most was the **shopping cart**. Think about what a broken cart means. A customer clicks "Add to cart", gets an error, and goes to another shop. That's money leaving on the busiest day of the year.

So Amazon wrote down a rule. It appears almost word for word in their 2007 paper: customers must be able to add items to their cart even if disks are failing, network routes are flapping, or data centres are being destroyed by tornadoes. The same paper says the cart service handled tens of millions of requests and over three million checkouts in a single day.

The team built a new system called **Dynamo**. The 2007 paper describing it is often called the moment the NoSQL market was born. Five years later, in 2012, Amazon turned the ideas into a public cloud service: **Amazon DynamoDB**. At Prime Day in June 2026, DynamoDB peaked at **192 million requests per second**, each answered in a few milliseconds.

> **Think about it before reading on:** you are Amazon's architect in January 2005. Buying a bigger server has already failed. What would you **give up** so that "Add to cart" never fails? You can't have everything.

*Sources: G. DeCandia et al., "Dynamo: Amazon's Highly Available Key-value Store", SOSP 2007; W. Vogels, "Amazon DynamoDB: a fast and scalable NoSQL database service", All Things Distributed, January 2012; AWS News Blog, Prime Day 2026 numbers.*

---

## Starting point: a relational database hits the ceiling

In Session 10 we saw managed relational databases: RDS, Azure SQL Database, Cloud SQL. Even managed, they share one design decision. There is **one primary server, and it takes every write**.

When that server becomes too slow, you buy a bigger machine. That's **scaling up** (vertical scaling), and it works for a long time. But:

- **There is a biggest machine**, and near the top its price climbs much faster than its power.
- **Every write goes to one place.** When that machine is patched or fails over, every write waits.
- **Read replicas help reads, not writes.**
- **Sharding a relational database by hand** is possible, and companies do it. But then the application must know which shard holds which customer, and joins and transactions across shards stop working. At that point you're already doing NoSQL, only by hand and without a vendor to help.

That ceiling is exactly what Amazon hit in December 2004.

---

## Stop 1. Why NoSQL exists

### The first move: scale out

The obvious answer, "more machines", done properly, is **scaling out** (horizontal scaling). Instead of one big primary, you spread the data across many ordinary machines. Each holds a slice, called a **partition** (or shard), and each slice is usually copied three times across availability zones. Need more capacity? Add machines and the data is spread again. There's no biggest machine any more, so in practice there's no ceiling.

But this raises the most important question of the whole session: **a request for customer 42 arrives. Which of the hundred machines holds it?** If the answer is "ask all hundred", nothing was gained. The system needs to know, instantly and without asking around, where each piece of data lives.

### The symbol for today: the key is the address

```
   CUST#42  ──►  hash()  ──►  partition 37
   partition     same key,     one machine,
   key           same number   a few milliseconds
```

Every item has a **partition key**. The database runs it through a **hash function**, which turns `CUST#42` into a number, and that number says which partition holds the item. No index lookup and no asking around: it's arithmetic, so it takes the same time with a thousand partitions or a million.

The whole philosophy of NoSQL follows from this:

| | What happens | Cost |
| --- | --- | --- |
| **The question contains the key** | The database goes straight to one partition | A few milliseconds, at any size |
| **The question lacks the key** ("all customers in Kraków") | The database has no idea where to look, so it reads every partition | Slow, and you pay for everything it reads |

That's why the slogan for today is:

> **Design for the question, not for the data.** You choose the key so that your important questions contain it.

A cloakroom works the same way. With a ticket number, the attendant walks straight to the hook. Without one ("it's a blue coat"), they have to check every hook.

### What you give up, on purpose

| You give up | You get back |
| --- | --- |
| **Joins.** A join needs rows from two tables in the same place at the same time. Spread across a hundred machines by different keys, a join means shipping data between machines, the slow thing we wanted to avoid. So most NoSQL databases simply don't offer joins: you store data **already joined**, the way you'll read it. | **The same latency at 1 GB and at 100 TB.** |
| **Ad-hoc questions.** In SQL you can ask tomorrow a question you didn't think of today. In NoSQL, a question the keys weren't designed for means a full scan. You need to know your questions up front. | **Writes that scale** by adding partitions. |
| **Sometimes, always reading the latest write.** With three copies of every slice, a read may hit a copy that hasn't yet received the newest write. | **Built-in copies** across zones, and often across regions. |
| **One schema enforced by the database.** | **Usually serverless:** no instance to size or patch. |

> NoSQL isn't SQL with features missing. It's a different deal.

### The theory in one slide: CAP and PACELC

**CAP** says: when the network between your copies breaks (a **P**artition in the network sense), you must choose. Either you keep answering and risk returning stale data (**A**vailability), or you refuse to answer until the copies agree (**C**onsistency). During the break you can't have both.

Amazon's cart chose **availability**: better to accept "Add to cart" and sort out a conflict later than to show an error.

Network breaks are rare, though. **PACELC** adds the part that matters every day: **E**lse, when everything is healthy, you still choose between **L**atency and **C**onsistency. Waiting for every copy to confirm costs milliseconds on every request. Microsoft's own Cosmos DB documentation describes its consistency levels in exactly these PACELC terms (Stop 4).

### Eventual vs strong reads: the same 30 milliseconds

At time 0 you change your delivery address. The write lands on copy A and is on its way to B and C. At 10 ms you refresh the page, and your read happens to go to copy C, which doesn't have the change yet. With an **eventually consistent** read you see the old address. By 30 ms all three copies agree.

With a **strongly consistent** read the database makes sure you get the latest version, by reading from the leader copy. It's a bit slower and costs more: in DynamoDB a strongly consistent read costs **twice** as much as an eventually consistent one.

| Eventual is fine | Needs strong |
| --- | --- |
| Likes, reviews, a news feed, a product page | Tickets left, a balance just before a transfer, a setting you just saved |

### Almost, but not quite: "NoSQL means no schema"

It's true that the database doesn't enforce a schema. Two items in the same DynamoDB table can have completely different attributes, and nobody runs `ALTER TABLE`.

But the schema didn't disappear. **It moved into your application code.** Every piece of code that reads an order expects certain fields. If one service writes `total` and another writes `amount`, the database won't stop either of them, and your reports will be quietly wrong. Keys are a schema in the strongest sense: you can't change a table's partition key later without copying everything into a new table.

> **Schema-on-read, not schema-less.** Somebody still owns the schema; it just isn't the database.

---

## Stop 2. Four families, one trick

"NoSQL" is a poor name, because it says what these databases are *not*. Here is what they are. There are four main families, and all four use the trick from the symbol: **a key decides where the data lives**.

| Family | Shape of the data | Typical use | Examples |
| --- | --- | --- | --- |
| **Key-value** | key → opaque value | sessions, carts, caches | Redis, DynamoDB |
| **Document** | key → JSON document the database understands | product catalogues, user profiles, content | Firestore, Cosmos DB, MongoDB |
| **Wide-column** | row key → many sorted columns | time series, IoT, logs, clickstreams | Bigtable, Cassandra, HBase |
| **Graph** | nodes + edges | fraud rings, recommendations, social networks | Neptune, Cosmos DB (Gremlin), Spanner Graph |

The families overlap: most big cloud products cover two or three of them. DynamoDB, for example, sits on the border between key-value and document.

### Same data, two shapes

Here is one order, stored twice.

```
KEY-VALUE                              DOCUMENT
key:   ORDER#1042                      {
value: ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓                   "id": "ORDER#1042",
       (bytes; the database                "status": "SHIPPED",
        doesn't look inside)               "customer": {"id": 42, "name": "Anna K."},
                                           "items": [
get("ORDER#1042") → blob                     {"sku": "P-7", "name": "Kettle",
                                              "qty": 1, "price": 129.00}
                                           ]
                                         }
```

- In the **key-value** view, the database sees a key and a value it never looks inside. To find the order's status you fetch the whole thing and parse it yourself.
- In the **document** view the database understands the structure: it can index `status`, return only `items`, or update one field without rewriting the rest.

Look at what's inside: the customer's name and the product name are **copied into the order**. In a relational database that would be a join across three tables. Here it is stored already joined, the way the order page will read it. That's "store it the way you read it" in its simplest form. Stop 3 deals with what this duplication costs.

### Wide-column: Bigtable

Wide-column is the least intuitive family, so take sensors as an example.

| row key | cf:temp | cf:humidity | cf:battery |
| --- | --- | --- | --- |
| sensor17#9999-0942 | 21.4 | 48 | 87% |
| sensor17#9999-0941 | 21.5 | 47 | |
| sensor17#9999-0940 | 21.5 | 47 | 87% |
| sensor18#9999-0942 | 19.8 | 55 | 62% |

- Each row has **one row key**, and rows are stored **sorted by that key**. That's the only index, and the whole design tool.
- If the key is the sensor ID, then `#`, then a **reversed timestamp**, all readings of one sensor sit next to each other, newest first. "The last hour from sensor 17" becomes one short read of neighbouring rows, fast even across billions of rows.
- Columns are grouped into **column families** (`cf:` above) and can be added freely per row. That's where "wide" comes from.

Google published the Bigtable paper in 2006, and **HBase**, part of the Hadoop ecosystem, was built from it. That's next week's topic.

**The trap:** if the row key *starts* with the timestamp, every new write lands at the end of the sorted range, on one machine. That's a hot spot (Stop 3).

### Graph, and a newcomer

Graph databases store nodes and edges as first-class objects. The classic question: is this new account connected, through shared phone numbers, devices or cards, to accounts we already know are fraudulent? In SQL that's a chain of self-joins of unknown depth. In a graph it's a short traversal. Cloud options: **Amazon Neptune**, **Cosmos DB for Apache Gremlin** and Google's **Spanner Graph**.

The newcomer is **vector search**: storing embeddings and finding "the most similar items" for AI applications. It isn't so much a fifth family as a feature almost every NoSQL service has added (Cosmos DB, Firestore, Bigtable, and DynamoDB through integrations).

### Exercise: which family would you pick?

<details>
<summary><b>1.</b> A shopping cart, looked up by session ID.</summary>

Key-value: one key, one value, read and write the whole thing.
</details>

<details>
<summary><b>2.</b> A product catalogue: laptops, T-shirts and books, each with different attributes.</summary>

Document: a laptop has RAM and screen size, a T-shirt has size and fabric. Document databases store that naturally and can index the fields.
</details>

<details>
<summary><b>3.</b> 10 billion sensor readings a day, read by device and time range.</summary>

Wide-column: a huge write rate and reads by device and time range. Bigtable territory.
</details>

<details>
<summary><b>4.</b> Is this new account linked, through phones and cards, to a known fraudster?</summary>

Graph. (If you answered "DynamoDB" for 1 and 2, you're right too: the big products span families.)
</details>

---

## Stop 3. Design by question

This is where NoSQL projects succeed or fail. Most failures don't come from choosing the wrong product. They come from choosing the right product and then designing the table as if it were relational.

### The order flips

| | Step 1 | Step 2 | Step 3 |
| --- | --- | --- | --- |
| **Relational** | Model the entities, normalise | Create the tables | Write any query you need, later |
| **NoSQL** | **List the questions** the application asks, with how often | **Design keys** so each frequent question contains one | Load the data in that shape |

In relational design, the database can answer questions you never thought of, because joins can combine anything. In NoSQL the thinking moves to the beginning: **harder to design, easier to run.**

When a new question appears a year later, you don't rewrite a query. You usually add an index or copy the data into a new shape. That's not a failure; it's the normal life of a NoSQL table.

### Our shop, step 1: write the questions down before any table

This is the shop from the live demo.

| # | Question the application asks | How often | Must be fast? |
| --- | --- | --- | --- |
| Q1 | Show customer 42's profile | very often | yes |
| Q2 | Show customer 42's orders, newest first | very often | yes |
| Q3 | List all orders SHIPPED in December | a few times a day | yes |
| Q4 | Buy the last item in stock without overselling | every checkout | yes, and correct |
| — | Revenue by city and month | monthly | no → the warehouse (Session 11) |

Frequency matters: a question asked 50,000 times a minute has to be perfect; a monthly report can be slow. Notice what's *not* in the table. "Revenue by city and month" is an analytics question. In a real company you'd stream the orders from DynamoDB into the warehouse and answer it there: **NoSQL for the transactions, the warehouse for the history.**

### Our shop, step 2: two keys, a partition key and a sort key

DynamoDB, and in a similar way Cosmos DB, gives you a two-part key:

- The **partition key** (`PK`) decides the machine. That's our symbol.
- The **sort key** (`SK`) orders items *inside* that partition.

Everything with the same partition key is stored together, sorted. That group is called an **item collection**.

```
PK (partition)   SK (sort)
───────────────  ────────────────────────
CUST#42          PROFILE
CUST#42          ORDER#2026-10-14#01775
CUST#42          ORDER#2026-12-02#01992
CUST#43          PROFILE
CUST#43          ORDER#2026-11-30#00412
PROD#7           META   (stock: 3)
```

Customer 42's profile and all of customer 42's orders share the partition key `CUST#42`. The sort key says what each item is: `PROFILE`, or `ORDER#` plus the date. Because items are sorted, "orders newest first" comes for free, and "orders from December" is just a range on the sort key.

- **Q1** is a `GetItem` with both keys: `PK = CUST#42, SK = PROFILE`.
- **Q2** is a `Query`: `PK = CUST#42 AND begins_with(SK, "ORDER#")`. One partition, one read of neighbouring items.

Customers, orders and products all live in **one table** with generic key names (`PK`, `SK`). This is called **single-table design**. We've just answered two questions, profile and orders, **without a join**, because we stored them together.

### Our shop, step 3: a second question needs a second key

Q3, "all orders shipped in December", doesn't contain a customer ID. With the main keys it would be a full scan.

The fix is a **global secondary index (GSI)**. You tell DynamoDB: also keep a copy of the orders keyed differently, with partition key `STATUS#SHIPPED` and the date as the sort key. DynamoDB maintains that copy on every write.

```
GSI1PK            GSI1SK
────────────────  ──────────
STATUS#SHIPPED    2026-12-01
STATUS#SHIPPED    2026-12-03
STATUS#SHIPPED    2026-12-07
```

Now Q3 is a `Query` on the index: `GSI1PK = STATUS#SHIPPED AND GSI1SK BETWEEN 2026-12-01 AND 2026-12-31`.

Two things to keep in mind:

1. **The index is a copy.** It costs storage, and every write to the table is also a write to the index, so you pay twice.
2. **It's updated asynchronously**, so reads from a GSI are eventually consistent.

> One important question, one key. When there's a new question, add a key, not a join.

### The classic trap: the hot partition

Scale-out only works if the load **spreads** across partitions. Each partition has a limit: in DynamoDB, roughly **3,000 reads and 1,000 writes per second** per partition. If one key gets most of the traffic, that partition is overloaded while the others sit idle, and requests are throttled. Adding capacity to the table doesn't help, because the problem is a single partition.

| Keys that get hot | Fixes |
| --- | --- |
| Today's date as the partition key: everyone writes "today" | Choose a key with many distinct values, used evenly |
| A celebrity's profile or a viral product: millions of reads on one key | Put a cache in front of hot reads (DAX, Redis) |
| `STATUS#NEW` in our own index: every new order lands there | Spread a hot key: `STATUS#NEW#0` … `STATUS#NEW#9`, and read all ten |
| A timestamp at the front of a Bigtable row key | Put the device ID before the time |

### Almost, but not quite: "duplicating data is always a design error"

In relational design, duplication is a bug, because two copies drift apart. In NoSQL it's a **deliberate tool**: the customer's name inside the order, the order copied into the index. Storage is cheap; a join across a hundred machines isn't.

The worry is half right, though:

| Safe to copy | Needs a sync process |
| --- | --- |
| Values that are a **snapshot in time**: the delivery address on a shipped order, the price actually paid | Values that **change** and must match everywhere: a product name, a customer's current email |

For the second kind you need a process that updates every copy, for example **DynamoDB Streams** triggering an AWS Lambda function.

> Don't ask "is this duplicated?" Ask "what happens when the original changes?"

---

## The live demo: repeat it yourself

The demo builds the shop from Stop 3 in **Amazon DynamoDB** and asks it the four questions. It runs in the **AWS Academy Learner Lab** terminal or **AWS CloudShell**, region `us-east-1`, and takes about 20 minutes. All files are in [`scripts/`](scripts).

```bash
# in the folder with both files
bash nosql-demo-dynamodb-aws.sh            # step by step; press Enter to go on
bash nosql-demo-dynamodb-aws.sh cleanup    # deletes the table
```

The script uses on-demand capacity and 5,520 small items, so the whole run costs a tiny fraction of a cent. What to watch at each step:

1. **Create the table.** Notice what you *don't* specify: no server size and no columns. Only the two key attributes, one index, and `PAY_PER_REQUEST`.

   ```bash
   aws dynamodb create-table --table-name Shop \
     --attribute-definitions AttributeName=PK,AttributeType=S AttributeName=SK,AttributeType=S \
                             AttributeName=GSI1PK,AttributeType=S AttributeName=GSI1SK,AttributeType=S \
     --key-schema AttributeName=PK,KeyType=HASH AttributeName=SK,KeyType=RANGE \
     --billing-mode PAY_PER_REQUEST \
     --global-secondary-indexes '[{"IndexName":"GSI1","KeySchema":[{"AttributeName":"GSI1PK","KeyType":"HASH"},{"AttributeName":"GSI1SK","KeyType":"RANGE"}],"Projection":{"ProjectionType":"ALL"}}]'
   ```

2. **Load the data** with `nosql-demo-load-shop.py`: 500 customers, 20 products and 5,000 orders in one table. Then open *Explore items* in the DynamoDB console: items with different attributes sit side by side (schema-on-read). Note `PROD#7`, a kettle with only 3 left in stock.
3. **Q1, `GetItem`:** the full key, one item, **0.5 capacity units** (one eventually consistent read).
4. **Q2, `Query` vs `Scan`, the key moment.** The query returns customer 42's eight orders, sorted by date, for about one capacity unit. Then the same question as a `Scan` with a filter:

   ```bash
   aws dynamodb scan --table-name Shop \
     --filter-expression "PK = :c AND begins_with(SK, :o)" \
     --expression-attribute-values '{":c":{"S":"CUST#42"},":o":{"S":"ORDER#"}}' \
     --select COUNT --return-consumed-capacity TOTAL
   ```

   Compare `Count` with `ScannedCount`: the same eight results, but the scan read **all 5,520 items** and consumed dozens of capacity units. Same answer, very different bill. Now imagine 500 million items.
5. **Q3, `Query` on the index:** about twenty orders shipped in December, read cheaply from `GSI1`, with no customer ID in the question.
6. **Q4, the conditional write:** four buyers try to buy three kettles. Each runs `SET stock = stock - 1` with the condition `stock >= 1`. Stock goes 2, 1, 0, and the fourth buyer gets `ConditionalCheckFailedException`. No lock, no transaction manager, no overselling: the check and the write are one atomic step. When one condition isn't enough, DynamoDB also has transactions across up to 100 items (`TransactWriteItems`).
7. **Clean up.** On-demand costs nothing while idle, but storage does. Always delete what you create.

| Question | Operation | What it read | Lesson |
| --- | --- | --- | --- |
| Q1 profile | `GetItem` | 1 item | the key is the address |
| Q2 orders | `Query` | one partition, a few items | sort key = free ordering |
| Q2 the wrong way | `Scan` + filter | the whole table | right answer, huge bill |
| Q3 shipped in Dec | `Query` on GSI | one index partition | a new question gets a new key |
| Q4 last kettle | conditional `UpdateItem` | 1 item, atomically | correctness without locks |

### The same table as code (Terraform)

Session 7 showed that infrastructure should live in code. [`scripts/terraform/`](scripts/terraform) has the shop in all three clouds:

| Folder | What it creates |
| --- | --- |
| [`aws/`](scripts/terraform/aws) | The demo's DynamoDB table: `PK` + `SK`, index `GSI1`, on-demand billing, TTL on `expires_at` |
| [`azure/`](scripts/terraform/azure) | A serverless Cosmos DB account (NoSQL API, Session consistency), a database and a container partitioned by `/PK`, with a composite index on `status` + `orderDate` |
| [`gcp/`](scripts/terraform/gcp) | A Firestore database in Native mode in Warsaw (`europe-central2`), with a composite index on `status` + `orderDate` for the `orders` collection |

```bash
cd scripts/terraform/aws
terraform init
terraform plan        # the last line should say "1 to add"
terraform apply
TABLE=$(terraform output -raw table_name) python3 ../../nosql-demo-load-shop.py
terraform destroy
```

Notice how short the AWS file is: only the **key** attributes are declared. Everything else in the items is schema-on-read. Each `main.tf` starts with a comment explaining how to run it. All three work with Terraform or OpenTofu. If your shell has neither installed, set it up as in Session 7.

---

## Stop 4. Three clouds, four flagship services

By now the products should look like variations on one theme.

### The landscape

Read this table row by row, not column by column.

| Family | AWS | Azure | Google Cloud |
| --- | --- | --- | --- |
| **Key-value / document (flagship)** | DynamoDB | Cosmos DB (NoSQL API) | Firestore |
| **MongoDB-compatible** | Amazon DocumentDB | Azure DocumentDB | Firestore with MongoDB compatibility |
| **Wide-column** | Keyspaces (for Apache Cassandra) | Cosmos DB for Apache Cassandra | Bigtable |
| **Graph** | Neptune | Cosmos DB for Apache Gremlin | Spanner Graph |
| **In-memory key-value** | ElastiCache, MemoryDB | Azure Managed Redis | Memorystore |

Every cloud offers MongoDB-compatible services because MongoDB is the most popular document database, and companies want to move to the cloud without rewriting code. **Watch the names:** in November 2025 the vCore-based Azure Cosmos DB for MongoDB was renamed **Azure DocumentDB**. It's not related to **Amazon DocumentDB**, which is AWS's own MongoDB-compatible service. Two clouds, one product name.

### AWS: Amazon DynamoDB, the direct heir of the cart

| | |
| --- | --- |
| **Model** | Key-value and document; partition key + optional sort key; items up to **400 KB**; global and local secondary indexes |
| **Capacity** | **On-demand** (pay per request) or **provisioned** (reserved read and write capacity units per second, cheaper for steady traffic). AWS cut on-demand prices by **50%** in November 2024, so on-demand is now the sensible default for most new tables |
| **Consistency** | Eventually consistent reads by default; strongly consistent reads on request, at twice the read cost |
| **Beyond the basics** | Transactions across up to 100 items (since 2018), **Streams** (a change feed other services react to), **TTL** (free expiry of old items), point-in-time recovery up to **35 days** (the same idea as Session 10) |
| **Multi-region** | **Global tables**: a table replicated to several regions, each accepting writes |

Proof of scale: over the four days of Prime Day 2026, DynamoDB handled **59 trillion** requests.

> **Default for a new table:** on-demand. Switch to provisioned once traffic is steady and measured.

"NoSQL has no transactions" is another near miss: DynamoDB, Cosmos DB and Firestore all support transactions, each with its own limits.

### Azure: Cosmos DB, one engine, many APIs, any region

Cosmos DB differs from DynamoDB in three ways.

1. **Many APIs on one engine.** The native one is the **NoSQL API**: JSON documents queried with a SQL-like language. There are also APIs that speak the **MongoDB, Cassandra, Gremlin and Table** protocols, so existing applications can move without rewriting their drivers.
2. **Global distribution is the headline feature.** You add regions with a click, and you can enable writes in every region.
3. **The currency is the Request Unit (RU).** Every read, write and query is priced in RUs. A point read of a 1 KB item costs about **1 RU**. You either provision RU per second (manually or with autoscale) or use **serverless** mode and pay per RU consumed.

Data lives in **containers**, each with a **partition key**. A logical partition (all items with one key value) can hold up to **20 GB**. Same symbol, same rules, different vocabulary.

**The trap:** a query that crosses partitions or isn't well indexed can cost many times a point read, and you only find out from the request charge returned with every response. Read that number while you're developing, not on the invoice.

### Azure's signature feature: five consistency levels instead of two

Most distributed databases offer two choices, strong or eventual. Cosmos DB offers five, on a spectrum:

```
Strong ── Bounded staleness ── Session (default) ── Consistent prefix ── Eventual
◄── more consistency                     lower latency, higher availability, lower cost ──►
```

| Level | What it guarantees |
| --- | --- |
| **Strong** | Every read sees the latest write, everywhere. Highest latency, and it limits what multi-region setups can do |
| **Bounded staleness** | Reads may lag, but by no more than *K* versions or *T* seconds |
| **Session** (default) | Within one client session you always read your own writes, in order. Others may see your change a moment later |
| **Consistent prefix** | You never see writes out of order, but you may see an older state |
| **Eventual** | Fastest and cheapest, no ordering guarantee |

**Session** is the one to remember. When I change my address I see the new one at once, and someone else sees it a moment later. That's what most applications need. In PACELC terms, moving right on the spectrum trades consistency for latency and availability. Amazon's cart lived happily near the right-hand end.

### Google Cloud: Firestore, the database your phone talks to directly

Firestore is a document database with a twist: it was built for mobile and web apps through **Firebase**.

```
users/                 (collection)
 └─ anna42             (document)
     ├─ name: "Anna K."
     ├─ city: "Kraków"
     └─ orders/        (sub-collection)
         └─ o1042
             ├─ status: "SHIPPED"
             └─ total: 129.00
```

- **Collections of documents**, and documents can hold sub-collections: users, then each user's orders, as a tree.
- **Real-time and offline.** An app subscribes to a query and Firestore pushes every change to it within moments. If the phone goes offline, the SDK keeps working against a local cache and syncs when it's back. Good for chats, shared lists and live scoreboards.
- **Security rules** decide which user may read which document, so the app can talk to the database without a backend of your own in between.
- **Two editions.** *Standard* is the classic one, priced per document read, write and delete. *Enterprise* adds a much richer query engine and **MongoDB compatibility** (generally available since August 2025), priced in units of data read and written.
- **Serverless**, scales to zero, with a free daily quota for one database per project (the first one created): a good fit for your final project.

### Google Cloud: Bigtable, very big and very fast

Bigtable is the opposite end from Firestore: not a phone app with a thousand users, but petabytes and millions of operations per second.

| | |
| --- | --- |
| **Model** | Wide-column (Stop 2): one sorted row key, column families |
| **Scale** | One SSD node gives on the order of **17,000 reads or 14,000 writes per second** at under 5 ms; add nodes to scale linearly, or let autoscaling do it |
| **Pricing** | Per **node-hour**, plus storage. Google's documentation says it plainly: node charges apply even when the cluster is idle |
| **Compatibility** | Speaks the **HBase API**, so Hadoop-era applications move over easily |

Typical users: ad tech, financial market data, IoT, and features for personalisation models in machine learning.

> If your data fits comfortably in Firestore, Bigtable is overkill, and an expensive one.

### How you pay: four services, four currencies

Prices change every few months, so learn the **units**, not the numbers.

| | Pay per operation | Provisioned | Unit to remember |
| --- | --- | --- | --- |
| **DynamoDB** | On-demand (read and write request units) | RCU / WCU per second | writes rounded up to 1 KB, reads to 4 KB |
| **Cosmos DB** | Serverless (RUs consumed) | RU/s, manual or autoscale | a 1 KB point read ≈ 1 RU |
| **Firestore** | Per document operation (Standard) or per data unit (Enterprise) | — | free daily quota |
| **Bigtable** | — | nodes per hour | billed even when idle |

- Three of the four can bill **per operation**, so a quiet table costs almost nothing. All of them except Firestore also have a **provisioned** model, which is cheaper at steady high load but bills around the clock.
- **Unit sizes matter.** DynamoDB rounds writes up to 1 KB and reads up to 4 KB, so an item of 1.1 KB costs **two** write units every time it's written. Keep items small. Don't put big files in the database: store them in object storage (Session 8) and keep the link.
- **The hidden multipliers:** every secondary index is another write, and every extra region is another full copy.

---

## Stop 5. Choosing well

Knowing the products is half of it. The other half is knowing when **not** to use them.

### A decision in four questions

| If… | Then |
| --- | --- |
| Your questions are unknown and analysts explore new ones every week | A relational database, or the warehouse (Sessions 10–11) |
| You need joins and transactions across many entities (accounting, ERP) | A relational database (Session 10) |
| Your questions are known key lookups that need predictable milliseconds at large or spiky scale | DynamoDB or Cosmos DB, or Firestore if a mobile or web app talks to the database directly |
| You have a huge stream of time-stamped writes, or the relationships *are* the data | Bigtable, or a graph service |

Most systems fail the first question for at least part of their data, and that's fine. Most companies start relational and move to NoSQL only the parts that hit the ceiling.

### Not either-or: polyglot persistence

A real online shop doesn't pick one database:

```
 Cart, sessions            Orders, payments          Product search
 DynamoDB                  RDS / Cloud SQL           a search engine
 spiky, key-based,         transactions,             full text, facets
 must never fail           audit, SQL
          \                       |                       /
           └──────────────►  Data warehouse (Session 11)  ◄┘
                             revenue by city and month
```

This is called **polyglot persistence**: each part of the system uses the database that fits its questions, and everything flows into the warehouse for analysis. The honest cost: every extra database is one more thing to secure, monitor, back up and pay for, and data has to be moved between them. So the rule isn't "use as many as possible". It's **add one when the questions clearly demand it.**

### Four classic traps, and the defence

| Trap | What happens | Defence |
| --- | --- | --- |
| **Scan in production** | Right answer, whole-table bill: a scan hidden in a function that runs on every page view. At 5,500 items you don't notice; at 500 million you get a bill and a slow site | Never call `Scan` on a request path. If a question needs a scan, it needs a key or an index |
| **Hot key** | One partition overloaded, the rest idle, requests throttled | Keys with many distinct values, write sharding, caching |
| **The invisible multiplier** | Each index is another write, each region another copy, and a 1.1 KB item costs two write units | Cost the model with real item sizes before launch |
| **The meter that never stops** | Provisioned capacity (RCU/WCU, Cosmos DB RU/s, Bigtable nodes) bills every hour, used or not. A provisioned test table forgotten for a year is the NoSQL version of the forgotten test VM | On-demand or serverless for anything that isn't steady; budgets with alerts |

If you remember only one: **Scan in production.**

### Exercise in pairs: a food-delivery app in Warsaw

**The app (fictional)** asks four questions:

- Show a restaurant's menu
- Show my last 10 orders
- Update each courier's position every 5 seconds
- List a restaurant's open orders right now

Answer before opening the hints. There's no single right answer: the grade is in the "because".

<details>
<summary><b>1.</b> For each question: partition key, sort key, or a secondary index?</summary>

Menu: `PK = RESTAURANT#id`, `SK = MENU#item`. Last orders: `PK = CUSTOMER#id`, `SK = ORDER#timestamp`, queried newest first with a limit of 10. Courier position: key `COURIER#id`, overwritten every 5 seconds, possibly with a TTL. A restaurant's open orders: a secondary index with partition key `RESTAURANT#id#OPEN`.
</details>

<details>
<summary><b>2.</b> Which key will get hot on a Friday at 19:00, and how do you cool it?</summary>

The open-orders index of a very popular restaurant on Friday evening, or a single `ALL_COURIERS` key if someone tries to list every courier. Fix: shard the key, or keep only open orders in a separate table.
</details>

<details>
<summary><b>3.</b> What would you keep in a relational database, and why?</summary>

Payments, invoices, restaurant contracts and settlements with couriers: anything involving money and auditors, where transactions and SQL matter.
</details>

<details>
<summary><b>4.</b> DynamoDB, Cosmos DB or Firestore? Defend it in one sentence.</summary>

DynamoDB or Cosmos DB for the back end. Firestore is a strong answer if the customer and courier apps need live updates on the map. Any answer defended by the questions is a good one.
</details>

---

## One idea, three forms

1. **Statement.** NoSQL databases scale by spreading data across many machines by key. The price is joins and ad-hoc queries, so you decide the questions first and shape the keys to fit them.
2. **Diagram.**

   ```
   key ──► hash() ──► partition
   the question      same key,     one machine, milliseconds.
   contains it       same number   No key in the question = read everything.
   ```

3. **Analogy.** A library and a cloakroom. A library has a catalogue: search by author, title or subject, any question you like. That's a relational database. A cloakroom is built for one question, "the coat for ticket 42", and answers it in seconds for a thousand people at once, which no library could do. But ask the cloakroom attendant for "all the blue coats" and they must check every hook. That's a `Scan`.

**Back to the cart.** Amazon's 2007 paper even admits the price it paid. To never refuse "Add to cart", Dynamo merged conflicting versions of a cart, and an item you had deleted could occasionally reappear. Amazon decided that was better than an error. That trade, availability and scale bought with joins, ad-hoc queries and a little consistency, is today's whole lecture inside one customer's cart.

> **Design for the question, not for the data.**

---

## Next week: Big Data with Hadoop and Spark

Your NoSQL table now holds a billion orders. NoSQL is brilliant at one question at a time, but "find every customer whose shopping pattern changed this year" has to touch every item. That's a different kind of machine: hundreds of workers reading in parallel.

Session 13 covers **Amazon EMR, Azure HDInsight / Databricks and Google Cloud Dataproc**. And there's a bridge from today: HBase, the open-source copy of the Bigtable paper, is part of the Hadoop ecosystem.

Something to think about: why is a `Scan` a disaster in DynamoDB but the whole point in Spark?

---

## Glossary

| Term | Meaning |
| --- | --- |
| **NoSQL** | Databases that don't use the relational table model; most scale out by key and give up joins |
| **Scale up / scale out** | Making one machine bigger (vertical), versus adding more machines (horizontal) |
| **Partition (shard)** | A slice of the data stored on one machine, usually copied to several zones |
| **Partition key** | The attribute whose hashed value decides which partition holds an item |
| **Sort key** | The attribute that orders items inside one partition (DynamoDB) |
| **Item collection** | All items that share one partition key value |
| **Hash function** | A function that turns a key into a number, always the same number for the same key |
| **Single-table design** | Storing several entity types (customers, orders, products) in one table with generic keys |
| **Access pattern** | A question the application asks, with how often it's asked |
| **GSI (global secondary index)** | A copy of a table's data with a different partition and sort key, maintained by DynamoDB |
| **Hot partition / hot key** | A partition or key that receives a disproportionate share of traffic and gets throttled |
| **Write sharding** | Adding a suffix to a hot key (`#0`…`#9`) to spread its writes across partitions |
| **Scan / Query / GetItem** | Read every item in the table / read items of one partition / read one item by its full key |
| **Conditional write** | A write that succeeds only if a condition on the current item is true, checked atomically |
| **Schema-on-read** | The database stores items without enforcing a schema; the code that reads them interprets the fields |
| **Key-value / document / wide-column / graph** | The four main NoSQL families (see Stop 2) |
| **Column family** | A group of columns stored together in a wide-column database |
| **CAP** | During a network partition, a distributed database must choose consistency or availability |
| **PACELC** | CAP plus the everyday trade-off: when there's no partition, latency versus consistency |
| **Eventual / strong consistency** | A read may return slightly stale data / a read always returns the latest write |
| **Session consistency** | Cosmos DB's default: you always read your own writes within a session |
| **On-demand / provisioned capacity** | Pay per request / reserve throughput per second and pay for it around the clock |
| **RCU / WCU** | DynamoDB read and write capacity units |
| **Request Unit (RU)** | Cosmos DB's currency for every operation; a 1 KB point read ≈ 1 RU |
| **Container** | Cosmos DB's equivalent of a table, with one partition key |
| **TTL (time to live)** | Automatic expiry of items after a set time |
| **Streams / change feed** | A log of every change to a table that other services can react to |
| **Global tables** | DynamoDB tables replicated to several regions, each accepting writes |
| **Polyglot persistence** | Using several different databases in one system, each for the questions it fits |
| **Vector search** | Finding the items most similar to a given one, using numeric embeddings |

---

## Self-check

You should be able to answer each of these in a few sentences without looking at your notes.

1. Why didn't "buy a bigger database server" solve Amazon's problem in 2004? What did they give up instead?
2. What is the difference between scaling up and scaling out? Why do read replicas not solve the write problem?
3. Draw the symbol for today and explain why a question without the key is expensive.
4. Name three things NoSQL databases give up and three things they get in return.
5. Explain CAP and PACELC in your own words. Which did Amazon's cart choose?
6. Give two screens that can live with eventually consistent reads and two that can't.
7. Is "NoSQL means no schema" true? Where does the schema go?
8. Match each family (key-value, document, wide-column, graph) to a real problem.
9. Why does design order flip between relational and NoSQL databases?
10. Design the keys for "customer 42's orders from December, newest first". Which operation answers it?
11. A colleague's DynamoDB table uses today's date as the partition key and is being throttled, even though the table has plenty of capacity. Explain and fix it.
12. Why does a Scan give the right answer and still count as a bug?
13. When is duplicating data safe, and when do you need a sync process?
14. Compare DynamoDB, Cosmos DB, Firestore and Bigtable in one sentence each.
15. What are the five Cosmos DB consistency levels, and which is the default?
16. A DynamoDB item is 1.1 KB. How many write units does each write cost, and what does that suggest?
17. Why can a forgotten Bigtable instance or provisioned table be more expensive than a busy on-demand one?

<details>
<summary>Answer to question 10</summary>

Partition key `PK = CUST#42`, sort key `SK = ORDER#<date>#<order id>`. A `Query` with `PK = CUST#42 AND SK BETWEEN "ORDER#2026-12-01" AND "ORDER#2026-12-31#99999"`, with `ScanIndexForward = false` to get newest first. Because items in a partition are sorted by the sort key, the date range and the ordering come for free: one partition, one read of neighbouring items.
</details>

<details>
<summary>Answer to question 11</summary>

Every write of the day goes to the same partition key, so it lands on one partition, which has its own limit (roughly 1,000 writes per second in DynamoDB), while the other partitions sit idle. More table capacity doesn't help because the bottleneck is a single partition. Fix: use a key with many distinct values that are used evenly (for example a customer or device ID, with the date in the sort key), or spread the date key with a suffix (`2026-12-18#0` … `#9`) and read all the suffixes when you need the whole day.
</details>

<details>
<summary>Answer to question 16</summary>

Two write units, because DynamoDB rounds every write up to the next 1 KB. It suggests keeping items small: shorten attribute names, move large or rarely read attributes to a separate item, and store big files in object storage with only a link in the database. The same rounding applies to reads, in 4 KB steps.
</details>

---

## Going further

- G. DeCandia et al., "Dynamo: Amazon's Highly Available Key-value Store", SOSP 2007
- F. Chang et al., "Bigtable: A Distributed Storage System for Structured Data", OSDI 2006
- Amazon DynamoDB documentation: [docs.aws.amazon.com/dynamodb](https://docs.aws.amazon.com/dynamodb/) and pricing: [aws.amazon.com/dynamodb/pricing](https://aws.amazon.com/dynamodb/pricing/)
- DynamoDB best practices for designing partition keys: [docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-partition-key-design.html](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-partition-key-design.html)
- Azure Cosmos DB documentation: [learn.microsoft.com/azure/cosmos-db](https://learn.microsoft.com/azure/cosmos-db/) and consistency levels: [learn.microsoft.com/azure/cosmos-db/consistency-levels](https://learn.microsoft.com/azure/cosmos-db/consistency-levels)
- Firestore documentation: [cloud.google.com/firestore/docs](https://cloud.google.com/firestore/docs) and pricing: [cloud.google.com/firestore/pricing](https://cloud.google.com/firestore/pricing)
- Bigtable documentation: [cloud.google.com/bigtable/docs](https://cloud.google.com/bigtable/docs)
- A. DeBrie, *The DynamoDB Book* (single-table design in depth)
