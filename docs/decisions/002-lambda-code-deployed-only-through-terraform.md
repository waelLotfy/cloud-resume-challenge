# ADR-002: Lambda Code Deployed Only Through Terraform

- **Status:** Accepted
- **Related Requirements:** [FR17](../requirements/functional-requirements.md#fr17-infrastructure-as-code-for-api-resources), [FR21](../requirements/functional-requirements.md#fr21-cicd-for-backend-code), [NFR5](../requirements/non-functional-requirements.md#nfr5-infrastructure-as-code), [NFR6](../requirements/non-functional-requirements.md#nfr6-gated-cicd-auto-deploy)

## Context

AWS Lambda function code can be updated either out-of-band via `aws lambda update-function-code` or declaratively through Terraform (`archive_file` + `aws_lambda_function.source_code_hash`).

## Decision

Deploy all Lambda code changes exclusively through `terraform apply` inside `.github/workflows/backend-deploy.yml`. Do not call `aws lambda update-function-code` from CI or local scripts.

## Rationale

- Terraform tracks each Lambda package via `source_code_hash`. Any deployment path that updates function code directly in AWS changes the live code hash behind Terraform's back, causing permanent drift on every subsequent `terraform plan` and daily drift check.
- Packaging Lambda archives with deterministic file modes (`output_file_mode = "0666"`) and LF line endings (`.gitattributes`) ensures identical hashes across Windows and Linux.

## Consequences

- Every backend code change goes through the full `plan` → manual approval (`prod` environment) → `apply` flow, even for minor Python edits.
- Live API smoke tests (`tests/integration/`) execute after `terraform apply` succeeds; there is no automatic rollback on smoke-test failure (remediation requires reverting the commit and re-running the gated deployment).
