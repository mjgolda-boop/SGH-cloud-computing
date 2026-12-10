# Session 11: Cloud Data Warehouses as PaaS

## Study materials

- [Study guide (EN)](study-guide-EN.md)

## Live demo scripts

Two Bash scripts for an in-class demo of roughly 20 minutes each. Both pause after every step and wait for Enter, so you set the pace.

### Google Cloud: BigQuery

[`lab/gcp/dwh_demo.sh`](lab/gcp/dwh_demo.sh) runs in Cloud Shell and works in the free BigQuery sandbox (no credit card). It shows columnar billing, the query plan, the results cache, a small star schema with a partitioned and clustered fact table, and the `maximum_bytes_billed` safety switch.

```bash
gcloud config set project YOUR_PROJECT
bash dwh_demo.sh            # the demo
bash dwh_demo.sh cleanup    # removes the warehouse_demo dataset
```

### AWS: Athena + S3 (Learner Lab)

[`lab/aws/dwh_demo_aws.sh`](lab/aws/dwh_demo_aws.sh) is for the AWS Academy Learner Lab, which doesn't offer Redshift. It uses the public NOAA GHCN-Daily dataset in `us-east-1` and compares a CSV table with a partitioned Parquet table, then adds a per-query scan limit on a workgroup.

```bash
bash dwh_demo_aws.sh prepare   # run before class: copies one year of data to your S3 bucket
bash dwh_demo_aws.sh           # the demo
bash dwh_demo_aws.sh cleanup   # drops the tables, database, workgroup and bucket
```

Do a dry run of both scripts before class. They haven't been tested end to end against every account type, and service availability in the Learner Lab can change.
