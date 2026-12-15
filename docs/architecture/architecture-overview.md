# Architecture Overview

Three-tier serverless architecture (Presentation / Logic / Data) on AWS (`eu-central-1`, with the CloudFront TLS certificate in `us-east-1`), managed with Terraform and deployed via GitHub Actions using OIDC-federated IAM roles.

<img width="949" height="1113" alt="ArchitecturalDesign" src="architecture-diagram.png" />

## V-Model Position

This document is the **Architecture** stage artifact of the V-Model SDLC, sitting between Requirements (`docs/requirements/`) and Implementation (`infrastructure/`, `frontend/`, `backend/`). Architectural components trace back to functional and non-functional requirements in [`docs/traceability-matrix.md`](../traceability-matrix.md).

## How a Request Flows

When a visitor loads `https://wael-amr.com` (or `https://www.wael-amr.com`), Amazon Route 53 resolves the domain via `A`/`AAAA` alias records to Amazon CloudFront, which serves cached static assets from a private Amazon S3 bucket over HTTPS (`TLSv1.2_2021`). Plain HTTP requests are redirected to HTTPS with HTTP 301.

After the HTML document loads, client-side JavaScript (`frontend/src/js/main.js`) sends an HTTPS `POST /visitorCount/increment` request to Amazon API Gateway (HTTP API v2) and displays the `visitorCount` returned directly in that response. API Gateway also exposes `GET /visitorCount` for read-only clients and automated integration tests. Each route integrates with its own Python 3.12 Lambda function (`get-visitor-count` for reads, `increment-visitor-count` for atomic increments) via `AWS_PROXY` v2.0. Each function accesses Amazon DynamoDB using its own scoped IAM role and returns `Cache-Control: no-store`.

Deployments are automated with GitHub Actions using three purpose-scoped OIDC IAM roles (see [`docs/github-actions-oidc-authentication.md`](../github-actions-oidc-authentication.md)):

- **Plan-only role:** Assumed by PR plan checks, daily drift checks, and the `plan` job of backend deployments (read-only access plus the S3 state lock object).
- **Terraform deploy role:** Assumed only by backend `apply` jobs that declare the `prod` GitHub Environment and pass manual reviewer approval. Terraform packages and deploys Lambda code alongside all AWS resources, keeping remote state in an S3 state bucket (`wael-crc-terraform-state`, provisioned separately in `infrastructure/bootstrap/`).
- **Frontend deploy role:** Assumed by pushes to `main` touching `frontend/src/**`; scoped strictly to syncing objects to the site bucket and creating/reading CloudFront cache invalidations, followed by live verification (`curl` + Playwright E2E tests).

## Security

### HTTPS & Origin Access
CloudFront terminates HTTPS at the edge using an ACM certificate issued in `us-east-1` (required by CloudFront regardless of the primary stack region `eu-central-1`), validated via Route 53 DNS records. The S3 site bucket blocks all public access, enforces `BucketOwnerEnforced` (ACLs disabled) and SSE-S3 (`AES256`), denies non-HTTPS transport, and grants `s3:GetObject` exclusively to the CloudFront distribution via Origin Access Control (OAC) scoped by `AWS:SourceArn`.

### Least-Privilege IAM & Observability
Each Lambda function has a dedicated execution role scoped to a single DynamoDB action on the visitor-count table (`dynamodb:GetItem` for `get-visitor-count`, `dynamodb:UpdateItem` for `increment-visitor-count`) and an inline CloudWatch Logs policy permitting only `logs:CreateLogStream` and `logs:PutLogEvents` on its own declared log group. Invoke permissions on API Gateway are narrowed per route (`/*/GET/visitorCount` and `/*/POST/visitorCount/increment`).

Three CloudWatch log groups (`/aws/lambda/get-visitor-count`, `/aws/lambda/increment-visitor-count`, and `/aws/apigateway/visitor-count-api`) are managed in Terraform with 14-day retention. API Gateway access logs emit structured JSON operational fields (`requestId`, `requestTime`, `httpMethod`, `routeKey`, `status`, `responseLength`, `responseLatency`, `integrationErrorMessage`) and omit visitor IP addresses and user agents.

## Design Decisions

Key architectural decisions are summarized below and documented in detail under [`docs/decisions/`](../decisions/):

- [ADR-001: Single Repository with Path-Filtered Pipelines](../decisions/001-single-repository-with-path-filtered-pipelines.md)
- [ADR-002: Lambda Code Deployed Only Through Terraform](../decisions/002-lambda-code-deployed-only-through-terraform.md)
- [ADR-003: Public Repository and Environment Approval Gate](../decisions/003-public-repository-and-environment-approval-gate.md)
- [ADR-004: Accepted Risks and Trade-Offs](../decisions/004-accepted-risks-and-trade-offs.md)

### No VPC / Subnets
All AWS service communication (Lambda to DynamoDB, GitHub Actions to AWS APIs, browser to API Gateway) uses AWS managed service endpoints secured with IAM policies rather than VPC network-boundary isolation. Placing Lambda in private subnets would require a Gateway VPC Endpoint for DynamoDB (free, but added networking configuration) and a paid NAT Gateway for any outbound internet access, adding complexity and potential cost without improving IAM-based authorization for this workload.

### DynamoDB over RDS
A visitor counter stores a single keyed counter with atomic increments and requires no relational schema or SQL queries. DynamoDB (`PAY_PER_REQUEST`, deletion protection enabled) scales to zero cost at low traffic, whereas RDS incurs continuous instance cost.

### Two Lambda Functions with Per-Function IAM
Read (`get-visitor-count`) and write (`increment-visitor-count`) operations are separated into two Lambda functions so IAM authorization enforces read-only (`dynamodb:GetItem`) vs. write-only (`dynamodb:UpdateItem`) access at the role boundary, while allowing independent monitoring, testing, and invoke-permission scoping.

### Lambda over EC2 / Fargate
The backend executes brief, event-driven invocations under low, intermittent traffic. Lambda bills per invocation and scales to zero when idle, avoiding the fixed cost and operational overhead of always-on compute.

### Terraform over AWS SAM / CDK
Terraform provides declarative, cloud-agnostic infrastructure management across all tiers (including presentation, DNS, IAM, and CI/CD federation) with remote state in S3 (`wael-crc-terraform-state`) and native S3 state locking.

### API Gateway HTTP API (v2) over REST API (v1) or Lambda Function URL
API Gateway HTTP API v2 provides a managed HTTPS front door with route-level method routing, native CORS configuration, stage-level rate/burst throttling (`10` RPS / `20` burst), and structured CloudWatch access logging at lower cost and lower latency than API Gateway REST API v1, while offering a more structured multi-route API boundary than a raw Lambda Function URL.

### S3 + CloudFront over AWS Amplify Hosting
Configuring S3, CloudFront OAC, ACM (`us-east-1`), Route 53, and the GitHub Actions deployment workflow directly keeps every security control (public access block, bucket policy, TLS policy, security headers, cache invalidation) explicit, auditable, and version-controlled in Terraform.

## Tiers

### 1. Presentation Tier

- **Purpose:** Serves the static resume website over HTTPS at the custom domain.
- **AWS Services:** Amazon S3 (private static origin), Amazon CloudFront (CDN, OAC, managed caching, custom CSP security headers policy, custom `404.html` error response), AWS Certificate Manager (`us-east-1`), Amazon Route 53 (DNS records).
- **Terraform Module:** [`infrastructure/modules/presentation`](../../infrastructure/modules/presentation)
- **Related Requirements:** [FR1](../requirements/functional-requirements.md#fr1-public-resume-access), [FR2](../requirements/functional-requirements.md#fr2-resume-written-in-html), [FR3](../requirements/functional-requirements.md#fr3-resume-styled-with-css), [FR4](../requirements/functional-requirements.md#fr4-static-website-hosting-on-s3), [FR5](../requirements/functional-requirements.md#fr5-https-for-the-static-website), [FR6](../requirements/functional-requirements.md#fr6-cloudfront-cdn-distribution), [FR7](../requirements/functional-requirements.md#fr7-custom-dns-domain-name), [FR8](../requirements/functional-requirements.md#fr8-domain-pointed-to-cloudfront), [FR9](../requirements/functional-requirements.md#fr9-route-53-as-dns-provider), [FR10](../requirements/functional-requirements.md#fr10-visitor-counter-display), [FR11](../requirements/functional-requirements.md#fr11-visitor-counter-implemented-in-javascript), [NFR1](../requirements/non-functional-requirements.md#nfr1-high-availability)

### 2. Logic Tier

- **Purpose:** Exposes the HTTP API mediating between the presentation tier and the data tier.
- **AWS Services:** Amazon API Gateway (HTTP API v2), AWS Lambda (Python 3.12), scoped IAM execution roles, Amazon CloudWatch Logs (three 14-day log groups).
- **Terraform Module:** [`infrastructure/modules/logic`](../../infrastructure/modules/logic)
- **Related Requirements:** [FR14](../requirements/functional-requirements.md#fr14-api-gateway-and-lambda-mediate-data-access), [FR15](../requirements/functional-requirements.md#fr15-lambda-function-code-in-python), [FR16](../requirements/functional-requirements.md#fr16-automated-tests-for-lambda-code), [FR25](../requirements/functional-requirements.md#fr25-logging-to-cloudwatch), [NFR7](../requirements/non-functional-requirements.md#nfr7-automated-backend-testing)

### 3. Data Tier

- **Purpose:** Persists the visitor counter state.
- **AWS Services:** Amazon DynamoDB (`PAY_PER_REQUEST`, deletion protection enabled).
- **Terraform Module:** [`infrastructure/modules/data`](../../infrastructure/modules/data)
- **Related Requirements:** [FR12](../requirements/functional-requirements.md#fr12-dynamodb-stores-visitor-count)

### Cross-Cutting Concerns

- **IAM & CI/CD Federation:** [`infrastructure/modules/cicd`](../../infrastructure/modules/cicd) provisions the GitHub OIDC identity provider and three scoped IAM roles (`plan`, `deploy`, `frontend`).
- **State Management:** [`infrastructure/bootstrap`](../../infrastructure/bootstrap) provisions the encrypted, versioned S3 state bucket (`wael-crc-terraform-state`) with native S3 lockfile support.
- **Observability:** Amazon CloudWatch Logs (14-day retention on Lambda and API Gateway access log groups).
- **Cost Control:** Free-Tier-aligned serverless choices, API stage throttling, and a manually configured monthly AWS Budget email alert (see [ADR-004](../decisions/004-accepted-risks-and-trade-offs.md)).
- **Related Requirements:** [FR13](../requirements/functional-requirements.md#fr13-no-direct-client-to-dynamodb-communication), [FR17](../requirements/functional-requirements.md#fr17-infrastructure-as-code-for-api-resources), [FR18](../requirements/functional-requirements.md#fr18-terraform-as-the-iac-tool), [FR19](../requirements/functional-requirements.md#fr19-automated-cicd-for-updates), [FR20](../requirements/functional-requirements.md#fr20-backend-source-control), [FR21](../requirements/functional-requirements.md#fr21-cicd-for-backend-code), [FR22](../requirements/functional-requirements.md#fr22-frontend-source-control-and-path-filtered-pipeline), [FR23](../requirements/functional-requirements.md#fr23-cicd-for-frontend-code), [FR24](../requirements/functional-requirements.md#fr24-automatic-cloudfront-cache-invalidation), [FR25](../requirements/functional-requirements.md#fr25-logging-to-cloudwatch), [NFR2](../requirements/non-functional-requirements.md#nfr2-free-tier-cost-constraint), [NFR3](../requirements/non-functional-requirements.md#nfr3-no-public-write-access-to-data), [NFR4](../requirements/non-functional-requirements.md#nfr4-no-credentials-in-source-control), [NFR5](../requirements/non-functional-requirements.md#nfr5-infrastructure-as-code), [NFR6](../requirements/non-functional-requirements.md#nfr6-gated-cicd-auto-deploy), [NFR8](../requirements/non-functional-requirements.md#nfr8-oidc-federated-cicd-authentication), [NFR9](../requirements/non-functional-requirements.md#nfr9-cost-alert)

## Module Boundaries

Modules under `infrastructure/modules/` do not reference each other directly. Each module exposes inputs (`variables.tf`) and outputs (`outputs.tf`) only; wiring between tiers happens explicitly in [`infrastructure/environments/prod/main.tf`](../../infrastructure/environments/prod/main.tf).
