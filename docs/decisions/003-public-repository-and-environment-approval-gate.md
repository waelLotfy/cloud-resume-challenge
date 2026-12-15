# ADR-003: Public Repository and Environment Approval Gate

- **Status:** Accepted
- **Related Requirements:** [NFR4](../requirements/non-functional-requirements.md#nfr4-no-credentials-in-source-control), [NFR6](../requirements/non-functional-requirements.md#nfr6-gated-cicd-auto-deploy), [NFR8](../requirements/non-functional-requirements.md#nfr8-oidc-federated-cicd-authentication)

## Context

Production infrastructure deployments require a manual approval gate enforced at the AWS IAM trust boundary (the deploy OIDC role trusts only tokens with `:environment:prod`). On the GitHub Free plan used by this account, GitHub Environment protection rules (required reviewers and branch deployment policies) are enforced only on public repositories.

## Decision

Keep the repository public so GitHub enforces the `prod` environment's required reviewer and `main`-only branch rule before issuing the `:environment:prod` OIDC token accepted by `github-actions-cloud-resume-deploy`.

## Rationale

- Ties production AWS write credentials directly to an enforced reviewer approval rather than relying solely on workflow convention.
- Aligns with the project's role as a public engineering portfolio.

## Consequences

- **Visibility constraint:** Never switch the repository to private without first replacing the approval gate; otherwise GitHub would stop enforcing required reviewers while AWS continued to accept `:environment:prod` tokens.
- **Public workflow logs and artifacts:** Workflow logs and the `tfplan` artifact uploaded between `plan` and `apply` in `.github/workflows/backend-deploy.yml` are readable on a public repository. Therefore, no secret, credential, or personal data may ever enter Terraform variables, outputs, state, or workflow logs.
- **Repository rename impact:** OIDC trust policies pin GitHub's immutable subject format (`repo:<owner>@<ownerId>/<repo>@<repoId>:...`). Renaming the repository invalidates the pinned subject and requires a manual Terraform apply of `infrastructure/modules/cicd` from an administrator workstation.
