# Acceptance Criteria

**Purpose:** Acceptance criteria define the observable, testable conditions that must be met to consider a requirement complete. Not every requirement in [`functional-requirements.md`](./functional-requirements.md) and [`non-functional-requirements.md`](./non-functional-requirements.md) requires a dedicated acceptance criterion — only those where verification is ambiguous or non-trivial. Requirements that are self-evidently binary, or already enforced by tooling/CI, are considered verified by their own statement and are not duplicated here.

## Acceptance Criteria Template

Only requirements with non-trivial or ambiguous verification get an entry here. Format:

### AC-<Requirement ID>: <Short title>
- **Requirement:** <FR<N> | NFR<N>>
- **Criterion:** <single pass/fail condition>
- **Verification:** <Unit test | Integration test | E2E test | Pipeline/CI validation | Inspection | Manual inspection>
- **Test Reference:** <path under tests/ or .github/workflows/, or explicit Inspection / Manual inspection marker>

---

## Acceptance Criteria

### AC-FR4-1: Public site returns resume
- **Requirement:** [FR1](./functional-requirements.md#fr1-public-resume-access), [FR4](./functional-requirements.md#fr4-static-website-hosting-on-s3)
- **Criterion:** Visiting the public HTTPS address (apex and `www`) returns the resume HTML with HTTP 200, and the direct S3 bucket URL is not publicly readable (HTTP 403)
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_site_availability.py`

### AC-FR5-1: HTTP redirects to HTTPS
- **Requirement:** [FR5](./functional-requirements.md#fr5-https-for-the-static-website)
- **Criterion:** Visiting the site over `http://` receives a 301 redirect to the `https://` address
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_https_redirect.py`

### AC-FR5-2: Valid TLS certificate
- **Requirement:** [FR5](./functional-requirements.md#fr5-https-for-the-static-website)
- **Criterion:** Browser shows a valid TLS certificate for the custom domain
- **Verification:** Manual inspection
- **Test Reference:** Manual inspection (verified 2026-12-15: valid ACM certificate for `wael-amr.com`, issued by `Amazon RSA 2048 S20`, valid 2026-12-08 to 2027-06-25)

### AC-FR7-1: Custom domain resolves to CloudFront
- **Requirement:** [FR7](./functional-requirements.md#fr7-custom-dns-domain-name)
- **Criterion:** DNS lookup of the custom domain (apex and `www`) returns valid address records
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_dns_resolution.py`

### AC-FR8-1: Custom domain served via CloudFront
- **Requirement:** [FR6](./functional-requirements.md#fr6-cloudfront-cdn-distribution), [FR8](./functional-requirements.md#fr8-domain-pointed-to-cloudfront)
- **Criterion:** GET request to the custom domain returns HTTP 200 and response headers (`x-amz-cf-id`, `via`) confirm the response was served via CloudFront
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_cloudfront_routing.py`

### AC-FR10-1: Visitor counter displays on load
- **Requirement:** [FR10](./functional-requirements.md#fr10-visitor-counter-display)
- **Criterion:** `#visitor-count` displays a numeric value on page load within 15 seconds
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_visitor_counter_display.py`

### AC-FR10-2: Visitor counter increments on refresh
- **Requirement:** [FR10](./functional-requirements.md#fr10-visitor-counter-display)
- **Criterion:** Reloading the page increments the displayed visitor count by at least 1
- **Verification:** E2E test
- **Test Reference:** `tests/e2e/test_visitor_counter_display.py`

### AC-FR12-14-1: API returns and increments visitor count
- **Requirement:** [FR12](./functional-requirements.md#fr12-dynamodb-stores-visitor-count), [FR14](./functional-requirements.md#fr14-api-gateway-and-lambda-mediate-data-access)
- **Criterion:** `POST /visitorCount/increment` increments the DynamoDB visitor count by 1 and returns the updated numeric value; `GET /visitorCount` reads back that persisted value without modifying it
- **Verification:** Integration test
- **Test Reference:** `tests/integration/test_visitor_counter.py`, `tests/integration/test_api_contract.py`

### AC-FR12-14-2: Lambda handler logic (mocked)
- **Requirement:** [FR12](./functional-requirements.md#fr12-dynamodb-stores-visitor-count), [FR14](./functional-requirements.md#fr14-api-gateway-and-lambda-mediate-data-access)
- **Criterion:** Given a mocked DynamoDB client, invoking the read and increment Lambda handlers calls `get_item` / `update_item` with the expected key and atomic increment expression, converts `Decimal` to `int`, sets `Content-Type` and `Cache-Control: no-store`, and returns HTTP 500 on DynamoDB errors
- **Verification:** Unit test
- **Test Reference:** `tests/unit/test_get_visitor_count.py`, `tests/unit/test_increment_visitor_count.py`

### AC-FR21-1: Backend CI/CD pipeline succeeds
- **Requirement:** [FR21](./functional-requirements.md#fr21-cicd-for-backend-code)
- **Criterion:** A push to the `main` branch that changes the deployed infrastructure or the Lambda code results in a GitHub Actions run in which the plan job, the apply job (after manual approval), and the smoke-test job all complete successfully. A push that produces no planned changes ends after the plan job, with the apply and smoke-test jobs skipped.
- **Verification:** Pipeline/CI validation
- **Test Reference:** `.github/workflows/backend-deploy.yml`

### AC-FR23-1: Frontend CI/CD pipeline succeeds
- **Requirement:** [FR23](./functional-requirements.md#fr23-cicd-for-frontend-code)
- **Criterion:** A push to the `main` branch of this repository changing files under `frontend/src/` syncs the site to S3, invalidates CloudFront, and passes live verification checks
- **Verification:** Pipeline/CI validation
- **Test Reference:** `.github/workflows/frontend-deploy.yml`

### AC-FR24-1: CloudFront cache invalidation triggered
- **Requirement:** [FR24](./functional-requirements.md#fr24-automatic-cloudfront-cache-invalidation)
- **Criterion:** Following a completed frontend deployment, the CI/CD workflow logs show a successful CloudFront `create-invalidation` call and `invalidation-completed` wait
- **Verification:** Pipeline/CI validation
- **Test Reference:** `.github/workflows/frontend-deploy.yml`

### AC-FR25-1: Lambda and API Gateway logging configured in CloudWatch
- **Requirement:** [FR25](./functional-requirements.md#fr25-logging-to-cloudwatch)
- **Criterion:** CloudWatch log groups for both Lambda functions and the API Gateway HTTP API are declared in Terraform with 14-day retention, API Gateway stage access logging is enabled in structured JSON format without logging visitor IP addresses or user agents, and each Lambda role holds a scoped inline logging policy for its own log group
- **Verification:** Inspection
- **Test Reference:** Inspection (`infrastructure/modules/logic/main.tf`, `infrastructure/environments/prod/imports.tf`)

### AC-NFR2-1: Free tier cost maintained
- **Requirement:** [NFR2](./non-functional-requirements.md#nfr2-free-tier-cost-constraint)
- **Criterion:** AWS Cost Explorer shows $0 or near-$0 charges after 1 week of testing
- **Verification:** Manual inspection
- **Test Reference:** Manual inspection (verified 2026-12-15: 7-day AWS Cost Explorer total $19.55 attributable to one-time Route 53 domain registration; ongoing serverless runtime services within Free Tier)

### AC-NFR6-1: Backend deploy is approved and verified
- **Requirement:** [NFR6](./non-functional-requirements.md#nfr6-gated-cicd-auto-deploy)
- **Criterion:** A backend deployment run pauses at the production environment's approval step before applying, shows the planned changes in the run summary, and ends with a successful post-deployment smoke-test job.
- **Verification:** Pipeline/CI validation
- **Test Reference:** `.github/workflows/backend-deploy.yml`

### AC-NFR6-2: Frontend deploys automatically and is verified
- **Requirement:** [NFR6](./non-functional-requirements.md#nfr6-gated-cicd-auto-deploy)
- **Criterion:** A push to the `main` branch that changes files under `frontend/src/` results in a workflow run that syncs the site to S3, invalidates the CloudFront cache, passes the fast `curl` gate, and passes `pytest tests/e2e`.
- **Verification:** Pipeline/CI validation
- **Test Reference:** `.github/workflows/frontend-deploy.yml`

---

## Acceptance Criteria Register

| ID | Requirement | Criterion | Verification | Test Reference |
|----|-------------|-----------|---------------|-----------------|
| [AC-FR4-1](#ac-fr4-1-public-site-returns-resume) | [FR1](./functional-requirements.md#fr1-public-resume-access), [FR4](./functional-requirements.md#fr4-static-website-hosting-on-s3) | Public HTTPS site returns 200; direct S3 returns 403 | E2E test | `tests/e2e/test_site_availability.py` |
| [AC-FR5-1](#ac-fr5-1-http-redirects-to-https) | [FR5](./functional-requirements.md#fr5-https-for-the-static-website) | HTTP returns 301 redirect to HTTPS | E2E test | `tests/e2e/test_https_redirect.py` |
| [AC-FR5-2](#ac-fr5-2-valid-tls-certificate) | [FR5](./functional-requirements.md#fr5-https-for-the-static-website) | Valid TLS certificate shown | Manual inspection | Manual inspection (verified 2026-12-15: `Amazon RSA 2048 S20`, valid until 2027-06-25) |
| [AC-FR7-1](#ac-fr7-1-custom-domain-resolves-to-cloudfront) | [FR7](./functional-requirements.md#fr7-custom-dns-domain-name) | Custom domain resolves via DNS | E2E test | `tests/e2e/test_dns_resolution.py` |
| [AC-FR8-1](#ac-fr8-1-custom-domain-served-via-cloudfront) | [FR6](./functional-requirements.md#fr6-cloudfront-cdn-distribution), [FR8](./functional-requirements.md#fr8-domain-pointed-to-cloudfront) | Domain served via CloudFront headers | E2E test | `tests/e2e/test_cloudfront_routing.py` |
| [AC-FR10-1](#ac-fr10-1-visitor-counter-displays-on-load) | [FR10](./functional-requirements.md#fr10-visitor-counter-display) | Counter shows number on load | E2E test | `tests/e2e/test_visitor_counter_display.py` |
| [AC-FR10-2](#ac-fr10-2-visitor-counter-increments-on-refresh) | [FR10](./functional-requirements.md#fr10-visitor-counter-display) | Counter increments on reload | E2E test | `tests/e2e/test_visitor_counter_display.py` |
| [AC-FR12-14-1](#ac-fr12-14-1-api-returns-and-increments-visitor-count) | [FR12](./functional-requirements.md#fr12-dynamodb-stores-visitor-count), [FR14](./functional-requirements.md#fr14-api-gateway-and-lambda-mediate-data-access) | POST increments; GET reads persisted count | Integration test | `tests/integration/test_visitor_counter.py`, `tests/integration/test_api_contract.py` |
| [AC-FR12-14-2](#ac-fr12-14-2-lambda-handler-logic-mocked) | [FR12](./functional-requirements.md#fr12-dynamodb-stores-visitor-count), [FR14](./functional-requirements.md#fr14-api-gateway-and-lambda-mediate-data-access) | Lambda handler logic (mocked DynamoDB) | Unit test | `tests/unit/test_get_visitor_count.py`, `tests/unit/test_increment_visitor_count.py` |
| [AC-FR21-1](#ac-fr21-1-backend-cicd-pipeline-succeeds) | [FR21](./functional-requirements.md#fr21-cicd-for-backend-code) | Backend CI/CD pipeline succeeds | Pipeline/CI validation | `.github/workflows/backend-deploy.yml` |
| [AC-FR23-1](#ac-fr23-1-frontend-cicd-pipeline-succeeds) | [FR23](./functional-requirements.md#fr23-cicd-for-frontend-code) | Frontend CI/CD pipeline succeeds | Pipeline/CI validation | `.github/workflows/frontend-deploy.yml` |
| [AC-FR24-1](#ac-fr24-1-cloudfront-cache-invalidation-triggered) | [FR24](./functional-requirements.md#fr24-automatic-cloudfront-cache-invalidation) | Cache invalidation call succeeds | Pipeline/CI validation | `.github/workflows/frontend-deploy.yml` |
| [AC-FR25-1](#ac-fr25-1-lambda-and-api-gateway-logging-configured-in-cloudwatch) | [FR25](./functional-requirements.md#fr25-logging-to-cloudwatch) | Log groups, retention, and API access logs declared | Inspection | Inspection (`infrastructure/modules/logic/main.tf`, `infrastructure/environments/prod/imports.tf`) |
| [AC-NFR2-1](#ac-nfr2-1-free-tier-cost-maintained) | [NFR2](./non-functional-requirements.md#nfr2-free-tier-cost-constraint) | $0/near-$0 cost after 1 week | Manual inspection | Manual inspection (verified 2026-12-15: $19.55 7-day total from one-time domain registration; runtime services within Free Tier) |
| [AC-NFR6-1](#ac-nfr6-1-backend-deploy-is-approved-and-verified) | [NFR6](./non-functional-requirements.md#nfr6-gated-cicd-auto-deploy) | Backend deployment is approved and verified | Pipeline/CI validation | `.github/workflows/backend-deploy.yml` |
| [AC-NFR6-2](#ac-nfr6-2-frontend-deploys-automatically-and-is-verified) | [NFR6](./non-functional-requirements.md#nfr6-gated-cicd-auto-deploy) | Frontend deployment is automatic and verified | Pipeline/CI validation | `.github/workflows/frontend-deploy.yml` |

---
_Acceptance criteria are written selectively — not every requirement needs one._
