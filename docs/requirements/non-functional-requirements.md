# Non-Functional Requirements

This document is the single source of truth for non-functional
requirements (NFR1–NFR9) of the Cloud Resume Challenge project — covering
qualities such as performance, security, availability, cost, and
maintainability rather than specific features. Each requirement must be
traceable to:

- An architecture element in [`docs/architecture/architecture-overview.md`](../architecture/architecture-overview.md)
- One or more acceptance criteria in [`docs/requirements/acceptance-criteria.md`](./acceptance-criteria.md)
- A GitHub Issue and row in [`docs/traceability-matrix.md`](../traceability-matrix.md)
- Verification method(s) (tests under `tests/`, CI validation, or inspection)

## Requirement ID Convention

- Non-functional requirements use the prefix `NFR` followed by a
  sequential number, e.g. `NFR1`, `NFR2`, ... `NFR9`.
- IDs are never reused or renumbered once assigned.
- Each requirement should reference the GitHub Issue tracking its
  implementation once created (e.g. `Tracked by #<issue-number>`).

## Requirement Template

Use the following template for each non-functional requirement:

```markdown
### NFR<N>: <Short title>

- **Category:** <Performance | Security | Availability | Cost | Maintainability | Usability | Compliance>
- **Description:** <The quality attribute the system must exhibit>
- **Rationale:** <Why this requirement exists>
- **Related Architecture:** <link to architecture doc section>
- **Acceptance Criteria:** <link(s) to acceptance-criteria.md, or "Self-evident — no dedicated AC" if verification is trivial>
- **Tracked by:** #<issue-number>
- **Verification Method:** <Test | Analysis | Inspection | Demonstration>
```

## Non-Functional Requirements

### NFR1: High availability

- **Category:** Availability
- **Description:** The resume website shall be highly available (S3 + CloudFront gives this near-free).
- **Rationale:** A resume site should be reachable at all times, since it may be viewed by recruiters at any moment.
- **Related Architecture:** [Presentation Tier](../architecture/architecture-overview.md#1-presentation-tier)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#31](https://github.com/waelLotfy/cloud-resume-challenge/issues/31)
- **Verification Method:** Demonstration

### NFR2: Free Tier cost constraint

- **Category:** Cost
- **Description:** The system shall run within AWS Free Tier for low traffic.
- **Rationale:** Keeps operating costs at (or near) zero during development and low-traffic usage.
- **Related Architecture:** [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** [AC-NFR2-1](./acceptance-criteria.md#ac-nfr2-1-free-tier-cost-maintained)
- **Tracked by:** [#32](https://github.com/waelLotfy/cloud-resume-challenge/issues/32)
- **Verification Method:** Manual inspection

### NFR3: No public write access to data

- **Category:** Security
- **Description:** No public writing access to the database; API should not allow arbitrary writes; least-privilege IAM roles.
- **Rationale:** Prevents abuse or tampering of the visitor counter and other application state.
- **Related Architecture:** [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#33](https://github.com/waelLotfy/cloud-resume-challenge/issues/33)
- **Verification Method:** Inspection

### NFR4: No credentials in source control

- **Category:** Security
- **Description:** AWS credentials shall not be committed to source control.
- **Rationale:** Prevents credential leakage and unauthorized AWS account access.
- **Related Architecture:**  [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#34](https://github.com/waelLotfy/cloud-resume-challenge/issues/34)
- **Verification Method:** Inspection

### NFR5: Infrastructure as Code

- **Category:** Maintainability
- **Description:** Infrastructure shall be defined as code (Terraform), not manually clicked in the console.
- **Rationale:** Ensures reproducibility, version control, and peer review of infrastructure changes.
- **Related Architecture:**  [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#35](https://github.com/waelLotfy/cloud-resume-challenge/issues/35)
- **Verification Method:** Inspection

### NFR6: Gated CI/CD auto-deploy

- **Category:** Maintainability
- **Description:** Frontend and backend shall each deploy automatically on a push to the main branch that changes their respective paths. Backend deployments shall require review of the planned changes and manual approval, and both deployments shall be verified by automated checks immediately afterwards.
- **Rationale:** Keeps deployments automated while ensuring that production changes are reviewed and that a failed deployment is detected immediately.
- **Related Architecture:** [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** [AC-FR21-1](./acceptance-criteria.md#ac-fr21-1-backend-cicd-pipeline-succeeds), [AC-FR23-1](./acceptance-criteria.md#ac-fr23-1-frontend-cicd-pipeline-succeeds), [AC-NFR6-1](./acceptance-criteria.md#ac-nfr6-1-backend-deploy-is-approved-and-verified), [AC-NFR6-2](./acceptance-criteria.md#ac-nfr6-2-frontend-deploys-automatically-and-is-verified)
- **Tracked by:** [#38](https://github.com/waelLotfy/cloud-resume-challenge/issues/38)
- **Verification Method:** Pipeline/CI validation

### NFR7: Automated backend testing

- **Category:** Maintainability
- **Description:** Backend logic (Lambda) shall have automated unit tests; infrastructure changes shall be validated before deploying.
- **Rationale:** Reduces regressions and catches issues before they reach production.
- **Related Architecture:** [Logic Tier](../architecture/architecture-overview.md#2-logic-tier)
- **Acceptance Criteria:** [AC-FR12-14-2](./acceptance-criteria.md#ac-fr12-14-2-lambda-handler-logic-mocked), [AC-FR21-1](./acceptance-criteria.md#ac-fr21-1-backend-cicd-pipeline-succeeds)
- **Tracked by:** [#39](https://github.com/waelLotfy/cloud-resume-challenge/issues/39)
- **Verification Method:** Integration Test/Pipeline/CI validation

### NFR8: OIDC-federated CI/CD authentication

- **Category:** Security
- **Description:** The CI/CD pipeline shall authenticate to AWS using short-lived credentials obtained via IAM OIDC federation with GitHub Actions, rather than long-lived IAM access keys.
- **Rationale:** Eliminates the risk of leaked long-lived credentials and follows AWS security best practices.
- **Related Architecture:** [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#40](https://github.com/waelLotfy/cloud-resume-challenge/issues/40)
- **Verification Method:** Inspection

### NFR9: Cost alert

- **Category:** Cost
- **Description:** A monthly AWS Budget with email notification shall be configured to alert if AWS costs exceed a defined threshold, preventing unexpected charges. This cost alert is maintained as a documented manual exception outside Terraform because the notification email address is personal data and the repository is public (see [ADR-004](../decisions/004-accepted-risks-and-trade-offs.md)).
- **Rationale:** Provides early warning of unexpected spend while keeping personal contact information out of a public repository.
- **Related Architecture:** [Cross-Cutting Concerns](../architecture/architecture-overview.md#cross-cutting-concerns)
- **Acceptance Criteria:** Self-evident — no dedicated AC
- **Tracked by:** [#41](https://github.com/waelLotfy/cloud-resume-challenge/issues/41)
- **Verification Method:** Manual inspection

## Non-Functional Requirements Register

| ID | Title | Category | Acceptance Criteria | Tracked by |
|----|-------|----------|----------------------|------------|
| [NFR1](#nfr1-high-availability) | High availability | Availability | Self-evident — no dedicated AC | [#31](https://github.com/waelLotfy/cloud-resume-challenge/issues/31) |
| [NFR2](#nfr2-free-tier-cost-constraint) | Free Tier cost constraint | Cost | [AC-NFR2-1](./acceptance-criteria.md#ac-nfr2-1-free-tier-cost-maintained) | [#32](https://github.com/waelLotfy/cloud-resume-challenge/issues/32) |
| [NFR3](#nfr3-no-public-write-access-to-data) | No public write access to data | Security | Self-evident — no dedicated AC | [#33](https://github.com/waelLotfy/cloud-resume-challenge/issues/33) |
| [NFR4](#nfr4-no-credentials-in-source-control) | No credentials in source control | Security | Self-evident — no dedicated AC | [#34](https://github.com/waelLotfy/cloud-resume-challenge/issues/34) |
| [NFR5](#nfr5-infrastructure-as-code) | Infrastructure as Code | Maintainability | Self-evident — no dedicated AC | [#35](https://github.com/waelLotfy/cloud-resume-challenge/issues/35) |
| [NFR6](#nfr6-gated-cicd-auto-deploy) | Gated CI/CD auto-deploy | Maintainability | [AC-FR21-1](./acceptance-criteria.md#ac-fr21-1-backend-cicd-pipeline-succeeds), [AC-FR23-1](./acceptance-criteria.md#ac-fr23-1-frontend-cicd-pipeline-succeeds), [AC-NFR6-1](./acceptance-criteria.md#ac-nfr6-1-backend-deploy-is-approved-and-verified), [AC-NFR6-2](./acceptance-criteria.md#ac-nfr6-2-frontend-deploys-automatically-and-is-verified) | [#38](https://github.com/waelLotfy/cloud-resume-challenge/issues/38) |
| [NFR7](#nfr7-automated-backend-testing) | Automated backend testing | Maintainability | [AC-FR12-14-2](./acceptance-criteria.md#ac-fr12-14-2-lambda-handler-logic-mocked), [AC-FR21-1](./acceptance-criteria.md#ac-fr21-1-backend-cicd-pipeline-succeeds) | [#39](https://github.com/waelLotfy/cloud-resume-challenge/issues/39) |
| [NFR8](#nfr8-oidc-federated-cicd-authentication) | OIDC-federated CI/CD authentication | Security | Self-evident — no dedicated AC | [#40](https://github.com/waelLotfy/cloud-resume-challenge/issues/40) |
| [NFR9](#nfr9-cost-alert) | Cost alert | Cost | Self-evident — no dedicated AC | [#41](https://github.com/waelLotfy/cloud-resume-challenge/issues/41) |

---
