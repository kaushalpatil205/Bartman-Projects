# Terraform AWS Starter

This repository contains the Terraform configuration for a multi-AZ AWS infrastructure stack as described in Days 1-6 of the course.

## Resources Created:
- VPC with public and private subnets across multiple AZs
- Internet Gateway (IGW) and Route Tables
- Optional NAT Gateway
- Security Groups for ALB, App (EC2), and DB layers
- IAM Role and Instance Profile for EC2 (with SSM managed core policy)
- Key Pair management

## How to Run:
```bash
terraform init
terraform fmt
terraform validate
terraform plan -var-file=dev.tfvars
terraform apply -var-file=dev.tfvars
```

## Teardown:
```bash
terraform destroy -var-file=dev.tfvars
```
