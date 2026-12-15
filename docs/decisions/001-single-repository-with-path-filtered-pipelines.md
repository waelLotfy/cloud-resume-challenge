# ADR-001: Single Repository with Path-Filtered Pipelines

- **Status:** Accepted
- **Related Requirements:** [FR20](../requirements/functional-requirements.md#fr20-backend-source-control), [FR22](../requirements/functional-requirements.md#fr22-frontend-source-control-and-path-filtered-pipeline), [NFR6](../requirements/non-functional-requirements.md#nfr6-gated-cicd-auto-deploy)

## Context

The frontend static site (`frontend/`), backend Lambda handlers (`backend/`), Terraform infrastructure (`infrastructure/`), test suites (`tests/`), and V-Model requirements and traceability documents (`docs/`) belong to a single system maintained by one owner. Splitting the frontend into a second GitHub repository was considered.

## Decision

Keep frontend, backend, infrastructure, tests, and documentation in a single GitHub repository (`waelLotfy/cloud-resume-challenge`) and enforce deployment separation using path-filtered GitHub Actions workflows (`.github/workflows/frontend-deploy.yml` for `frontend/src/**`; `.github/workflows/backend-deploy.yml` for `backend/**` and `infrastructure/**`) backed by distinct OIDC IAM roles.

## Rationale

- Preserves a single requirements traceability set (`docs/traceability-matrix.md`, `scripts/check_traceability.py`) and a single Terraform root (`infrastructure/environments/prod/`).
- Workflow `paths:` filters and separate OIDC roles provide independent frontend and backend release lifecycles without cross-repository coordination.
- Reduces operational overhead (one set of branch rules, issue tracking, CI workflows, and Dependabot configuration).

## Consequences

- Frontend and backend changes share a single commit history and issue tracker.
- Workflow path filters must be maintained accurately so frontend-only changes do not trigger backend Terraform runs and vice versa.
