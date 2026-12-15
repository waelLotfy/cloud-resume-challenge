# Infrastructure (Terraform)

All AWS infrastructure for the Cloud Resume Challenge project is defined in Terraform (`1.16.2`, `hashicorp/aws` `6.36.0`).

## Structure

```text
infrastructure/
├── bootstrap/                  # One-time remote state S3 bucket (local state, applied manually)
├── modules/
│   ├── presentation/           # Private S3 bucket, CloudFront distribution + OAC, ACM cert (us-east-1), Route 53 records
│   ├── logic/                  # API Gateway HTTP API v2, Lambda functions, scoped IAM roles, CloudWatch log groups
│   ├── data/                   # DynamoDB table (PAY_PER_REQUEST, deletion protection)
│   └── cicd/                   # GitHub OIDC identity provider and 3 scoped IAM roles (plan, deploy, frontend)
└── environments/
    └── prod/                   # Root module wiring tiers together, remote S3 backend, imports.tf, prod.auto.tfvars
```

## Design Principles

- **Module isolation:** Modules under `modules/` expose only `variables.tf` and `outputs.tf` and never reference each other directly. Cross-tier wiring lives in `environments/prod/main.tf`.
- **No VPC:** All AWS services communicate over AWS managed endpoints with IAM authorization. See [`docs/architecture/architecture-overview.md`](../docs/architecture/architecture-overview.md).
- **No long-lived credentials:** CI/CD workflows authenticate through GitHub OIDC federation. See [`docs/github-actions-oidc-authentication.md`](../docs/github-actions-oidc-authentication.md).
- **Committed provider lock files:** Both `environments/prod/.terraform.lock.hcl` and `bootstrap/.terraform.lock.hcl` are committed with multi-platform checksums (`windows_amd64`, `linux_amd64`, `darwin_arm64`, `darwin_amd64`).

## Local Development: Initializing the Terraform Backend

Terraform state for `environments/prod` is stored remotely in S3 (`wael-crc-terraform-state`, native S3 lockfile). The backend configuration in `environments/prod/backend.tf` omits the AWS profile because local development uses a named AWS SSO profile while CI uses ambient OIDC credentials.

Copy `environments/prod/terraform.tfvars.example` to `environments/prod/terraform.tfvars` (gitignored) and set `aws_profile` for local provider authentication.

### Initialize locally

1. Authenticate with AWS SSO:

   ```powershell
   aws sso login --profile <your-aws-sso-profile>
   ```

2. Initialize Terraform from `infrastructure/environments/prod`:

   ```powershell
   terraform init -backend-config="profile=<your-aws-sso-profile>"
   ```

If backend settings have changed since the last initialization, re-run with `-reconfigure`:

```powershell
terraform init -reconfigure -backend-config="profile=<your-aws-sso-profile>"
```

### Offline validation (no AWS credentials)

```powershell
terraform fmt -check -recursive infrastructure
terraform -chdir=infrastructure/environments/prod init -backend=false -input=false
terraform -chdir=infrastructure/environments/prod validate
terraform -chdir=infrastructure/bootstrap init -backend=false -input=false
terraform -chdir=infrastructure/bootstrap validate
```

## Bootstrap State Recovery Procedure

`infrastructure/bootstrap` creates the S3 bucket that stores `environments/prod` state, so its own state (`infrastructure/bootstrap/terraform.tfstate`) remains local and gitignored. If that local state file is ever lost, it can be reconstructed without recreating the bucket by importing the five existing resources from `infrastructure/bootstrap` (with local `terraform.tfvars` populated):

```powershell
cd infrastructure/bootstrap
terraform init
terraform import aws_s3_bucket.terraform_state wael-crc-terraform-state
terraform import aws_s3_bucket_server_side_encryption_configuration.terraform_state_encryption wael-crc-terraform-state
terraform import aws_s3_bucket_versioning.terraform_state_versioning wael-crc-terraform-state
terraform import aws_s3_bucket_public_access_block.terraform_state_block wael-crc-terraform-state
terraform import aws_s3_bucket_policy.terraform_state_policy wael-crc-terraform-state
terraform plan
```

`terraform plan` should then report no changes (or only intentional configuration updates).

## Troubleshooting

| Error | Cause | Resolution |
|---|---|---|
| `InvalidClientTokenId` / `403` from STS | SSO session expired | Re-run `aws sso login --profile <your-aws-sso-profile>` |
| `No valid credential sources found` | Profile not supplied at init | Re-run `terraform init -backend-config="profile=<your-aws-sso-profile>"` |
| `Saved plan is stale` | State changed between `plan` and `apply` | Re-run `plan` against the latest state before applying |
