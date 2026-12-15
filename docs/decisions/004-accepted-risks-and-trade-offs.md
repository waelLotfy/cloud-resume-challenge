# ADR-004: Accepted Risks and Trade-Offs

- **Status:** Accepted
- **Related Requirements:** [NFR2](../requirements/non-functional-requirements.md#nfr2-free-tier-cost-constraint), [NFR3](../requirements/non-functional-requirements.md#nfr3-no-public-write-access-to-data), [NFR5](../requirements/non-functional-requirements.md#nfr5-infrastructure-as-code), [NFR8](../requirements/non-functional-requirements.md#nfr8-oidc-federated-cicd-authentication), [NFR9](../requirements/non-functional-requirements.md#nfr9-cost-alert)

## Context

Operating a low-traffic personal portfolio within AWS Free Tier constraints requires pragmatic trade-offs between defense-in-depth controls, ongoing maintenance cost, and AWS billing impact. This record documents the known risks that were evaluated and explicitly accepted.

## Accepted Trade-Offs

### 1. Unauthenticated `POST /visitorCount/increment` Endpoint
- **Risk:** CORS restricts browser origins, not direct HTTP clients such as `curl`. An automated script can invoke `POST /visitorCount/increment` without authentication and inflate the counter.
- **Mitigation & Rationale:** API Gateway stage throttling caps all routes at 10 requests per second (burst 20), and the Lambda handler performs only a hardcoded atomic `+1` increment on a single key (`visitor_count`), preventing arbitrary writes. AWS WAF is omitted because its fixed monthly cost violates the Free Tier constraint (NFR2). Client-side deduplication (e.g., `sessionStorage`) is omitted because the counter intentionally counts page loads (AC-FR10-2).

### 2. Plan Role Uses AWS-Managed `ReadOnlyAccess`
- **Risk:** `github-actions-cloud-resume-plan` holds account-wide read permissions rather than a hand-enumerated service list.
- **Mitigation & Rationale:** The role contains zero write/mutate permissions (except acquiring/releasing the single `.tflock` object), the repository has a single maintainer, and GitHub does not issue OIDC tokens to untrusted fork pull requests under `on: pull_request`. Maintaining a custom read-only policy would require manual updates for every new AWS service or data source added to Terraform.

### 3. No IAM Permissions Boundary on Lambda Role Management
- **Risk:** `github-actions-cloud-resume-deploy` holds `iam:PutRolePolicy` and `iam:AttachRolePolicy` on the two Lambda execution roles (`ManageLambdaExecutionRoles`). Without an IAM Permissions Boundary, a malicious change approved through the deployment pipeline could attach broader permissions (such as administrative access) to a Lambda execution role and execute arbitrary AWS API calls from Lambda.
- **Mitigation & Rationale:** The `prod` GitHub Environment manual approval gate (enforced in the OIDC trust policy) and PR plan review serve as the primary preventive controls for this single-maintainer project. The escalation path is documented here so it is explicit and reviewable.

### 4. Cost Alert Configured Manually Outside Terraform
- **Risk:** The monthly AWS Budget email alert (NFR9) is not managed by Terraform and is therefore excluded from Terraform drift checks.
- **Mitigation & Rationale:** Configuring an email notification target in Terraform would require committing a personal email address to a public repository (or managing external secret injection for a single static budget). The cost alert is maintained manually in AWS Budgets as a documented exception to NFR5.

### 5. Local Bootstrap State File
- **Risk:** `infrastructure/bootstrap/` creates the S3 bucket that stores `environments/prod` state, so its own state (`infrastructure/bootstrap/terraform.tfstate`) stays local and gitignored. Loss of the workstation disk would lose that state file.
- **Mitigation & Rationale:** The bootstrap configuration manages only five rarely changed S3 bucket resources. A step-by-step `terraform import` recovery procedure is documented in [`infrastructure/README.md`](../../infrastructure/README.md#bootstrap-state-recovery-procedure).
