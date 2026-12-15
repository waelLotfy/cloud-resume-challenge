# Configuration Drift Policy

## Purpose

This document describes how configuration drift is detected and handled in
this project, which checks and controls are implemented, and which common
drift-detection measures were deliberately left out. Authentication and role
scoping for the pipelines are documented in
`github-actions-oidc-authentication.md`.

## What is configuration drift?

Drift is any gap between what `infrastructure/` (Terraform) declares and what
exists in AWS, caused by a manual console change, a bypassed pipeline run, or
a forgotten out-of-band edit. Terraform is the single source of truth for
the AWS resources it manages, so any such gap is unintended and should be
caught early rather than discovered during a later `terraform apply`.

## Detection

### Pull request check

Workflow: `.github/workflows/terraform-plan-pr.yml`

- Runs on every pull request that modifies `infrastructure/` or `backend/`.
- Authenticates with the **plan-only IAM role**, which is read-only. Pull
  request code is untrusted, so this workflow never receives credentials
  that can modify resources.
- Runs `terraform plan` and posts the result as a pull request comment,
  including standard output, standard error, and the exit code.
- Reports authentication and initialization failures on the pull request
  as well, so a failure before the plan step is not silent.
- Never applies anything.

### Scheduled check

Workflow: `.github/workflows/terraform-drift-check.yml`

- Runs daily at 06:00 UTC and can be started manually from the Actions tab.
- Uses the same read-only plan-only role and runs
  `terraform plan -detailed-exitcode` against the current state of `main`.
- Exit code 0 means no drift. Exit code 2 means the plan found differences:
  the run fails and the full plan is written to the run summary. Any other
  exit code means the plan itself failed, and the run also fails.
- This check detects drift introduced by any route other than a pull request,
  such as a console edit or a change made directly through the AWS CLI.

### Scope of the drift check

The check covers everything in `infrastructure/environments/prod`. It does
not cover the following, which are managed by other means:

- **Site files in the S3 bucket**, deployed by the frontend pipeline.
- **The domain registration and its hosted zone**, created manually (see
  below). The records inside the zone are managed by Terraform and are
  covered.
- **The Terraform state bucket**, managed by the separate configuration in
  `infrastructure/bootstrap`, which is applied manually.

## Controlled change paths

### Infrastructure and Lambda code

Workflow: `.github/workflows/backend-deploy.yml`

1. **Plan.** A plan-only job computes the plan and writes it to the run
   summary.
2. **Approval.** The apply job declares the `prod` GitHub Environment, which
   requires the reviewer's approval and allows deployment only from `main`.
3. **Apply.** The apply job runs under the Terraform deploy role and applies
   the saved plan, so what was reviewed is what is applied. Terraform refuses
   a saved plan if the state has changed since it was created.
4. **Verification.** Smoke tests call the live API after the apply.

If the plan contains no changes, the apply and verification jobs are
skipped and no approval is requested.

### Site content

Workflow: `.github/workflows/frontend-deploy.yml`

Site files are not managed by Terraform. A push to `main` that changes
`frontend/src/` publishes the files to S3 under a narrow role that can only
upload objects and manage cache invalidations, clears the CloudFront cache,
and verifies that the live site responds correctly at its public address. No
approval is required.

## What happens when drift is detected?

1. The scheduled run fails and the diff is visible in the run summary.
2. The difference is investigated before any further `apply`, to determine
   whether it is an unintended manual change or a configuration error.
3. The resolution is either to revert the out-of-band change in AWS, or to
   encode the intended change in Terraform through a pull request.

Because the check compares `main` with the deployed state, a change that has
been merged but not yet deployed also appears as a difference until the
deploy workflow applies it.

## Who approves changes?

The repository owner reviews every pull request plan and approves every
production `apply` through the environment's required reviewer. There is
currently a single maintainer, so self-review is permitted; the approval step
exists regardless, so the pipeline matches how a team would operate.

## What is allowed manually vs. what must go through CI?

- **Terraform-managed resources are never changed in the AWS Console**
  (S3, CloudFront, DynamoDB, Lambda, API Gateway, CloudWatch log groups, IAM
  roles and policies, certificates, and DNS records). Every change is a
  Terraform code change, reviewed through a pull request. The two Lambda
  CloudWatch log groups were imported into Terraform state via
  `infrastructure/environments/prod/imports.tf` and are managed alongside the
  API Gateway access log group with 14-day retention.
- **Lambda code is deployed only by applying the Terraform configuration.**
  Deploying it any other way, for example by updating the function code
  directly, would change the live code hash behind Terraform's back and
  appear as drift on every following check.
- **Site content is deployed only by the frontend pipeline.** Terraform does
  not track these files, so the drift check cannot see manual uploads or edits
  to them; the rule is what keeps the bucket consistent with the repository.
- **Read-only console use is always permitted**: browsing resources,
  reading CloudWatch logs, checking metrics.
- **Exception: domain registration and its hosted zone.** Registering a domain
  cannot be automated through Terraform, and the registrar creates the hosted
  zone as part of registration. Both were created manually. Terraform
  references the zone by its ID and manages only the records inside it, so it
  cannot delete the zone. Records in that zone are changed only through
  Terraform.
- **Exception: the pipeline's own IAM roles.** Changes to the roles and trust
  policies that the pipeline itself assumes (`infrastructure/modules/cicd`),
  including updating the pinned repository identity after a repository
  rename, are applied manually from an administrator workstation, because the
  pipeline cannot assume a role until its trust policy permits it. These
  changes still go through a pull request when the pipeline is able to
  produce a plan. The Terraform deploy role deliberately has no permission to
  modify these roles, so a pipeline apply whose plan includes them fails by
  design and indicates a change that belongs on this manual path.
- Documentation changes do not require a pull request.

## Known source of false positives: non-reproducible Lambda packaging

Lambda code is packaged by Terraform (`archive_file`) and tracked through the
package's hash (`source_code_hash`). If the same source files produce
different zip archives on a developer machine and on the CI runner, the plan
reports both Lambda functions as changed even though nothing changed.

Controls in place:

- `.gitattributes` forces LF line endings, so files are byte-identical on
  Windows and Linux.
- The `archive_file` data sources set a fixed `output_file_mode` and exclude
  local build artifacts (`__pycache__`, `*.pyc`).

A drift report limited to `source_code_hash` on the Lambda functions, with no
change to the code, indicates a packaging difference rather than
infrastructure drift. It can be confirmed by comparing the `archive_file`
checksums in a local plan against those in the CI plan: they must be
identical.

## Implemented from the drift-prevention approach

- `terraform plan` check on every pull request touching `infrastructure/` or `backend/`
- Plan output posted as a pull request comment
- Daily scheduled `terraform plan` check, independent of pull requests
- Manual approval through a GitHub Environment before production `apply`
- A written drift policy (this document) covering what happens when drift is
  detected, who approves changes, and what may be changed manually versus
  through CI

## Deliberately not implemented

- **CloudFormation drift detection**: not applicable, since the project uses
  Terraform exclusively.
- **Slack or email notifications**: would add an external service dependency
  disproportionate to a single-account project. A failed workflow run, with
  GitHub's own failure notification, and its summary surface the same
  information.
- **AWS Config and Steampipe dashboards**: AWS Config carries ongoing
  per-resource recording cost and setup overhead, and is aimed at auditing
  drift across large, multi-account environments. For one account where
  Terraform is the sole source of truth, it is disproportionate.
