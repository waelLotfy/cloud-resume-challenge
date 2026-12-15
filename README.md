# Cloud Resume Challenge (AWS)

A serverless resume platform on AWS built with Terraform, Python, GitHub Actions, and OIDC-federated deployments, structured around a V-Model SDLC with end-to-end requirements traceability.

**Live site:** [https://wael-amr.com](https://wael-amr.com)

![Architecture Diagram](docs/architecture/architecture-diagram.png)

## Technology Stack

- **Presentation tier:** Amazon S3 (private bucket, Origin Access Control), Amazon CloudFront (HTTPS, `TLSv1.2_2021`, AWS-managed caching policy, custom CSP security headers policy, custom `404.html` error response), AWS Certificate Manager (`us-east-1`), Amazon Route 53 (`A`/`AAAA` alias records).
- **Logic tier:** Amazon API Gateway (HTTP API v2, CORS, stage throttling, structured JSON access logs), AWS Lambda (Python 3.12 — separate read-only `get-visitor-count` and write-only `increment-visitor-count` functions with per-function least-privilege IAM roles).
- **Data tier:** Amazon DynamoDB (`PAY_PER_REQUEST`, deletion protection enabled).
- **Observability:** Amazon CloudWatch Logs (14-day retention on all three log groups; no visitor IP addresses or user agents logged).
- **Infrastructure as Code & CI/CD:** Terraform `1.16.2` (remote S3 state with native lockfile), GitHub Actions authenticated via OIDC with three purpose-scoped IAM roles.
- **Testing & Quality:** `pytest`, `pytest-playwright` (headless Chromium E2E + API contract/smoke tests), `ruff`, `actionlint`, and automated traceability checks.

## How Deployments Work

**Backend & Infrastructure ([`.github/workflows/backend-deploy.yml`](.github/workflows/backend-deploy.yml)):** Pushes to `main` touching `backend/**` or `infrastructure/**` run a read-only `plan` job using the plan-only OIDC role, write the plan to the run summary, and upload the saved plan and packaged Lambda zips as an artifact. If changes are detected, the `apply` job pauses at the `prod` GitHub Environment for manual approval before assuming the deploy OIDC role and applying the exact saved plan. Lambda code is deployed exclusively through `terraform apply` so Terraform remains the single source of truth. Once `apply` succeeds, the `smoke-test` job verifies the live API with `pytest tests/integration`.

**Frontend ([`.github/workflows/frontend-deploy.yml`](.github/workflows/frontend-deploy.yml)):** Pushes to `main` touching `frontend/src/**` authenticate with a narrow frontend OIDC role that can only sync objects to the site bucket and create/read CloudFront invalidations. The workflow checks `index.html`, syncs `frontend/src/` to S3 with `--delete`, invalidates `/*` on CloudFront, waits for invalidation completion, runs a fast `curl` gate against `https://wael-amr.com`, and executes the Playwright E2E suite (`pytest tests/e2e`).

**Continuous Integration & Drift Detection:** Every pull request runs [`.github/workflows/ci.yml`](.github/workflows/ci.yml) (`ruff`, unit tests, `terraform fmt -check`, `terraform validate`, `actionlint`, and `scripts/check_traceability.py`). Pull requests touching `infrastructure/**` or `backend/**` also run [`.github/workflows/terraform-plan-pr.yml`](.github/workflows/terraform-plan-pr.yml) under the read-only plan role and post the plan as a PR comment. A daily scheduled job ([`.github/workflows/terraform-drift-check.yml`](.github/workflows/terraform-drift-check.yml)) detects out-of-band infrastructure drift.

## Repository Layout

| Directory | Purpose | V-Model Stage |
|---|---|---|
| [`docs/`](docs/) | Requirements, architecture overview, diagram, ADRs, drift & OIDC runbooks, traceability matrix | Requirements / Architecture |
| [`infrastructure/`](infrastructure/) | Terraform modules (`presentation`, `logic`, `data`, `cicd`), `environments/prod/`, and `bootstrap/` | Architecture / Implementation |
| [`frontend/`](frontend/) | Static HTML, CSS, JavaScript, and image assets | Implementation |
| [`backend/`](backend/) | Python 3.12 Lambda functions (`get_visitor_count`, `increment_visitor_count`) | Implementation |
| [`tests/`](tests/) | Unit (`tests/unit/`), live API integration (`tests/integration/`), and live E2E (`tests/e2e/`) suites | Testing |
| [`.github/workflows/`](.github/workflows/) | CI, PR plan, drift check, backend deploy, frontend deploy, and traceability workflows | Deployment |
| [`scripts/`](scripts/) | Requirements traceability consistency checker | Cross-cutting |

## Running Tests

Install the pinned test dependencies:

```bash
python -m pip install -r tests/requirements.txt
```

- **Unit tests (offline, no AWS credentials required):**
  ```bash
  python -m pytest tests/unit -v
  ```
- **API integration & contract tests (calls the live API; increments the visitor counter):**
  ```bash
  python -m pytest tests/integration -v
  ```
- **Site E2E tests (requires Chromium; increments the visitor counter):**
  ```bash
  python -m playwright install chromium
  python -m pytest tests/e2e -v
  ```
- **Traceability consistency check:**
  ```bash
  python scripts/check_traceability.py
  ```

See [`tests/README.md`](tests/README.md) for environment variable overrides (`API_BASE_URL`, `SITE_URL`).

## Documentation

- [Documentation Index](docs/README.md)
- [Functional Requirements (FR1–FR25)](docs/requirements/functional-requirements.md)
- [Non-Functional Requirements (NFR1–NFR9)](docs/requirements/non-functional-requirements.md)
- [Acceptance Criteria](docs/requirements/acceptance-criteria.md)
- [Requirements Traceability Matrix](docs/traceability-matrix.md)
- [Architecture Overview](docs/architecture/architecture-overview.md)
- [Architecture Decision Records](docs/decisions/)
- [GitHub Actions OIDC Authentication](docs/github-actions-oidc-authentication.md)
- [Configuration Drift Policy](docs/drift.md)
- [Contributing & Commit Conventions](CONTRIBUTING.md)
