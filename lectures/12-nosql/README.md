# Session 12: Non-relational (NoSQL) Databases in the Cloud

## Study materials

- [Study guide (EN)](study-guide-EN.md)

## Scripts

- [DynamoDB demo for AWS Learner Lab](scripts/nosql-demo-dynamodb-aws.sh): about 20 minutes, region `us-east-1`. Keep [nosql-demo-load-shop.py](scripts/nosql-demo-load-shop.py) in the same folder. Run `bash nosql-demo-dynamodb-aws.sh`, and `bash nosql-demo-dynamodb-aws.sh cleanup` afterwards.
- [Terraform: the demo shop on three clouds](scripts/terraform): the DynamoDB table from the demo ([aws](scripts/terraform/aws)), a serverless Cosmos DB account and container ([azure](scripts/terraform/azure)), and a Firestore database in Warsaw ([gcp](scripts/terraform/gcp)). Each `main.tf` starts with how to run it; `terraform destroy` removes everything.
