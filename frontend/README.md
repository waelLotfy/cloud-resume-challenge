# Frontend (Presentation Tier)

Static resume website served from a private Amazon S3 bucket via Amazon CloudFront with Origin Access Control (`infrastructure/modules/presentation`).

## Structure

```text
frontend/
└── src/
    ├── index.html
    ├── css/styles.css
    ├── js/main.js
    └── assets/img/
```

## Deployment & Verification

Changes under `frontend/src/**` pushed to `main` are deployed automatically by `.github/workflows/frontend-deploy.yml`, which syncs files to S3, invalidates CloudFront (`/*`), runs a fast `curl` gate, and executes the Playwright E2E suite in [`tests/e2e/`](../tests/e2e).
