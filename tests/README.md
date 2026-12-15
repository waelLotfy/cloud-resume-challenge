# Tests

Automated test suites for the Cloud Resume Challenge project, corresponding to the verification side of the V-Model SDLC and traced to [`docs/requirements/acceptance-criteria.md`](../docs/requirements/acceptance-criteria.md).

## Structure

| Directory | Scope | Requires Live AWS / Network |
|---|---|---|
| [`unit/`](./unit) | Offline Lambda handler tests (mocked `boto3` / DynamoDB) and traceability matrix schema tests | No |
| [`integration/`](./integration) | Live API Gateway → Lambda → DynamoDB smoke and contract tests (routing, 404s, CORS, `Cache-Control`) | Yes (public API endpoint; no AWS credentials) |
| [`e2e/`](./e2e) | Live site availability, private S3 `403`, HTTP `301` → HTTPS redirect, CloudFront headers, DNS resolution, and Chromium visitor-counter render/reload tests | Yes (public site; no AWS credentials) |

## Setup

```bash
python -m pip install -r tests/requirements.txt
```

For browser-based E2E tests (`tests/e2e/test_visitor_counter_display.py`), install Chromium once:

```bash
python -m playwright install chromium
```

On Linux CI runners, install OS dependencies alongside Chromium:

```bash
python -m playwright install --with-deps chromium
```

## Running Tests

- **Unit tests (run on every PR in `.github/workflows/ci.yml`):**
  ```bash
  python -m pytest tests/unit -v
  ```
- **API integration & contract tests (run post-deploy in `.github/workflows/backend-deploy.yml`):**
  ```bash
  python -m pytest tests/integration -v
  ```
  Optional override: `API_BASE_URL` (defaults to the deployed HTTP API endpoint). Note: running this suite invokes `POST /visitorCount/increment` and increments the live visitor counter.
- **Site E2E tests (run post-deploy in `.github/workflows/frontend-deploy.yml`):**
  ```bash
  python -m pytest tests/e2e -v
  ```
  Optional overrides: `SITE_URL` (defaults to `https://wael-amr.com`) and `S3_BUCKET_URL`. Note: the browser test increments the live visitor counter on load and reload.
