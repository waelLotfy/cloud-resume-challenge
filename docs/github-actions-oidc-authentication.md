# GitHub Actions to AWS Authentication via OIDC

## Purpose

This document describes how GitHub Actions workflows authenticate to AWS
without storing any long-lived credentials, how the trust relationship is
scoped, which IAM role each workflow uses and exactly what each role may do,
and which GitHub Actions concepts the CI/CD pipeline relies on.

## Background: the problem with static credentials

A conventional way to grant a CI pipeline access to a cloud account is to
generate a long-lived access key and store it as a CI secret. The credential
is valid indefinitely (until rotated) and reusable from anywhere. If it is
exposed through a misconfigured log, a compromised dependency, or a
workflow mistake, it remains a usable credential until someone notices and
revokes it.

OpenID Connect (OIDC) federation removes this risk by removing the stored
credential. No access key exists in the repository, in GitHub's secret
store, or on disk. Each workflow run authenticates with a token generated
for that run, which expires shortly afterward.

## The trust relationship

Three parties take part: GitHub's OIDC identity provider, the AWS account,
and the individual workflow run.

**Configured once, in advance:**

1. AWS trusts GitHub's OIDC provider as an identity source (an IAM OIDC
   identity provider).
2. IAM roles are created with trust policies that accept only tokens whose
   claims match an exact repository and event. A trust policy does not
   grant access to GitHub Actions in general.

**On every workflow run:**

1. GitHub generates a signed token (a JSON Web Token) whose claims identify
   the repository, the triggering event, and the ref.
2. The workflow presents the token to AWS Security Token Service through
   `AssumeRoleWithWebIdentity`.
3. AWS verifies the signature and checks that the claims satisfy the role's
   trust policy conditions.
4. If both checks pass, AWS issues temporary credentials limited to the
   permissions of that role. They are valid only for the duration of the
   run.

All roles, trust policies, and permissions are defined in Terraform
(`infrastructure/modules/cicd`).

## The subject claim

The trust policy's key condition is on the `sub` (subject) claim. Two facts
about it matter.

**The subject depends on how the job was triggered.**

| Trigger | Subject form (after the repository identity) |
|---|---|
| Push to a branch | `:ref:refs/heads/<branch>` |
| Pull request | `:pull_request` |
| Scheduled run | `:ref:refs/heads/<default branch>` |
| Job that declares a GitHub Environment | `:environment:<environment name>` (replaces the branch form for that job) |

A single trust condition therefore cannot cover every trigger, which is one
reason the pipeline uses separate roles. The environment form also allows a
role to be reachable only by jobs that pass an environment's protection
rules.

**The repository identity can include immutable IDs.** Repositories on
GitHub's immutable subject claim format embed the numeric owner ID and
repository ID after the names, joined with `@`:

```
repo:<owner>@<owner-id>/<repo>@<repo-id>:<event-specific suffix>
```

The IDs prevent a name-recycling attack: if an owner or repository name is
released and re-registered by someone else, a trust policy that pins only
the name could be satisfied by the new owner's tokens. A policy pinned to
the IDs cannot.

Trust policies in this project therefore pin the exact ID-based subject with
`StringEquals`, with no wildcards and no name-only fallback. The exact subject
a repository sends can be confirmed by decoding the claims of a token inside a
workflow run (printing the decoded claims, never the token itself). The
numeric IDs can be confirmed with the GitHub API
(`GET /repos/<owner>/<repo>`).

The pinned identity is a fixed, reviewed value in version-controlled
configuration. It is not derived from the running workflow's own context,
which would defeat the purpose of pinning.

## Three roles with different privileges

| Role | Trusted subject | Permissions | Used by |
|---|---|---|---|
| Plan-only | Pull request events; default-branch events | AWS-managed `ReadOnlyAccess`, plus a narrow write on the Terraform state lock object | Pull request plan check; scheduled drift check; the plan job of the backend deploy |
| Terraform deploy | Jobs that declare the `prod` environment | Service-scoped permissions on this project's resources, plus Terraform state access (listed below) | The apply job of the backend deploy, after approval |
| Frontend deploy | Pushes to the default branch | List, upload, and delete objects in the site bucket; create and read CloudFront invalidations (listed below) | The frontend deploy |

Each role's reach matches what its workflow needs:

- **Pull request code is untrusted.** `terraform init` and `plan` can execute
  code from the change under review, so any role available to pull request
  events must be unable to modify anything. The plan-only role can read
  broadly but cannot create, change, or delete any project resource.
- **Infrastructure changes are gated.** The Terraform deploy role can change
  the stack, so it is trusted only for jobs that declare the `prod`
  environment. The environment's required reviewer must approve before such
  a job starts, which makes the approval gate a condition of AWS access and
  not only a convention in the workflow file.
- **Site content deploys automatically.** Publishing site files is
  low-impact and should not wait for approval, so it uses a separate role
  that can only publish objects and manage cache invalidations. It holds no
  infrastructure permissions, so an automatic deploy cannot alter the stack.

The roles that the pipeline itself assumes are not manageable by the
pipeline. Changes to them are applied from an administrator workstation
(see `drift.md`).

## Permission policies

The lists below match the policies applied in AWS and defined in
`infrastructure/modules/cicd/main.tf`. Statement names are the `Sid` values
used in the policies.

### Terraform deploy role

The deploy role is scoped by service and by resource, not by individual
action. Terraform needs a wide set of actions to create, update, and delete
each resource type it manages, so the limits are the resource scoping below
and the approval gate in front of the role.

| Statement | Actions | Resources |
|---|---|---|
| `StateBucketAccess` | `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, `s3:ListBucket` | The Terraform state bucket and its objects |
| `ResumeBucketAccess` | `s3:*` | The site bucket and its objects |
| `CloudFrontAccess` | `cloudfront:*` | The site's CloudFront distribution and its origin access control |
| `ManageCloudFrontResponseHeadersPolicies` | `cloudfront:CreateResponseHeadersPolicy`, `cloudfront:DeleteResponseHeadersPolicy`, `cloudfront:GetResponseHeadersPolicy`, `cloudfront:GetResponseHeadersPolicyConfig`, `cloudfront:ListResponseHeadersPolicies`, `cloudfront:UpdateResponseHeadersPolicy` | All resources; AWS CloudFront does not support single-policy ARN scoping on ResponseHeadersPolicy actions |
| `DynamoDBTableAccess` | `dynamodb:*` | The visitor-count table |
| `LambdaFunctionAccess` | `lambda:*` | The two Lambda functions |
| `APIGatewayAccess` | `apigateway:*` | The API, everything beneath it, and API Gateway tags in the region |
| `ManageLambdaExecutionRoles` | `iam:GetRole`, `iam:CreateRole`, `iam:DeleteRole`, `iam:UpdateRole`, `iam:UpdateAssumeRolePolicy`, `iam:TagRole`, `iam:UntagRole`, `iam:PutRolePolicy`, `iam:GetRolePolicy`, `iam:DeleteRolePolicy`, `iam:ListRolePolicies`, `iam:AttachRolePolicy`, `iam:DetachRolePolicy`, `iam:ListAttachedRolePolicies`, `iam:ListInstanceProfilesForRole` | The two Lambda execution roles |
| `PassLambdaExecutionRoles` | `iam:PassRole`, only when the role is passed to `lambda.amazonaws.com` | The two Lambda execution roles |
| `ManageDnsRecords` | `route53:GetHostedZone`, `route53:ListTagsForResource`, `route53:ListResourceRecordSets`, `route53:ChangeResourceRecordSets` | The site's hosted zone |
| `ReadDnsChangeStatus` | `route53:GetChange` | Route 53 change records |
| `ManageCloudFrontCertificates` | `acm:*` | ACM certificates in `us-east-1` (the region CloudFront reads certificates from) |
| `RequestAndListCertificates` | `acm:RequestCertificate`, `acm:ListCertificates` | All resources; these two actions cannot be limited to a specific certificate |
| `ManageCloudWatchLogGroups` | `logs:CreateLogGroup`, `logs:DeleteLogGroup`, `logs:PutRetentionPolicy`, `logs:DeleteRetentionPolicy`, `logs:TagResource`, `logs:UntagResource`, `logs:ListTagsForResource`, `logs:ListTagsLogGroup` | The three project CloudWatch log groups (two Lambda functions and the API Gateway access log group) |
| `ManageApiGatewayLogDelivery` | `logs:CreateLogDelivery`, `logs:GetLogDelivery`, `logs:UpdateLogDelivery`, `logs:DeleteLogDelivery`, `logs:ListLogDeliveries`, `logs:PutResourcePolicy`, `logs:DescribeResourcePolicies`, `logs:DescribeLogGroups` | All resources; AWS does not support single-log-group ARN scoping for log delivery, resource policies, or `DescribeLogGroups` |

Deliberately not granted:

- Any change to the pipeline's own IAM roles and policies. Changes to those
  are applied manually (see `drift.md`).
- Any hosted zone action beyond reading it and changing records inside it, so
  the role cannot delete the zone.
- Access to any other AWS service.

### Frontend deploy role

| Statement | Actions | Resources |
|---|---|---|
| `ListResumeBucket` | `s3:ListBucket` | The site bucket |
| `PublishSiteFiles` | `s3:PutObject`, `s3:DeleteObject` | Objects in the site bucket |
| `InvalidateCache` | `cloudfront:CreateInvalidation`, `cloudfront:GetInvalidation` | The site's CloudFront distribution |

### Plan-only role

| Policy | Actions | Resources |
|---|---|---|
| AWS-managed `ReadOnlyAccess` | Read, list, and describe actions across AWS services | All resources |
| Inline `StateLockFileAccess` | `s3:PutObject`, `s3:DeleteObject` | The Terraform state lock object only |

The role cannot create, change, or delete any project resource. The only
write it holds is on the lock object that Terraform creates and removes
around each plan.

## Workflows and the roles they use

| Workflow | Trigger | Role | Changes AWS |
|---|---|---|---|
| `terraform-plan-pr.yml` | Pull request touching `infrastructure/` or `backend/` | Plan-only | No |
| `terraform-drift-check.yml` | Daily schedule; manual | Plan-only | No |
| `backend-deploy.yml` | Push to `main` touching `backend/` or `infrastructure/` | Plan job: plan-only. Apply job: Terraform deploy, after approval | Yes: infrastructure and Lambda code |
| `frontend-deploy.yml` | Push to `main` touching `frontend/src/` | Frontend deploy | Yes: site files and cache |

## Authenticating Terraform in CI vs. locally

The Terraform backend configuration contains no AWS profile. Locally, the
profile is supplied at initialization (`terraform init
-backend-config="profile=<profile>"`). In CI, the OIDC step places temporary
credentials in the environment, and Terraform picks them up through the
standard credential chain. The provider's `profile` variable defaults to
`null` so it resolves to nothing in CI.

## GitHub Actions concepts used in the pipeline

**Workflow file**
A YAML file under `.github/workflows/`. Each file defines one independent
pipeline.

**Trigger (`on:`)**
Defines what starts a workflow: a push, a pull request, a schedule
(`cron`, evaluated in UTC), or a manual dispatch. `paths:` filters restrict
a workflow to changes under specific directories, letting one repository run
effectively independent pipelines per area. Scheduled and manually dispatched
runs always use the workflow file on the default branch.

**`permissions: id-token: write`**
Required for any job that authenticates through OIDC. Without it, the job
cannot request a token and the exchange cannot occur. Permissions are
declared per job where possible, so jobs that do not authenticate receive
none.

**Job, steps, `runs-on`**
A job is an ordered sequence of steps on a freshly provisioned virtual
machine. Every job starts from a clean state; nothing persists between runs.
Because of that, Terraform state must live in a shared remote backend, and
anything one job produces for another must be passed explicitly.

**Artifacts**
Files passed between jobs. The backend deploy saves the Terraform plan and
the Lambda packages built during planning as an artifact, so the apply job
applies exactly the plan that was reviewed.

**`concurrency`**
A group name that serializes runs. Deploy workflows queue instead of running
in parallel, so two deployments cannot overlap.

**`aws-actions/configure-aws-credentials`**
Performs the token exchange given a role ARN. Later steps in the job call
AWS with the resulting temporary credentials.

**`TF_INPUT: "0"`**
Prevents Terraform from prompting for missing input. A missing variable
fails immediately with a clear error instead of hanging the run.

**Handling untrusted output**
Command output that originates from pull request content (such as plan
output) is never interpolated into script source. It is passed to a
purpose-built action as a plain string or read from a file, so its contents
cannot execute as code.

**GitHub Environments**
A named environment (`prod`) with protection rules: a required reviewer,
and deployment restricted to the `main` branch. A job that declares the
environment pauses until the reviewer approves, and receives the
environment-based subject that only the Terraform deploy role trusts.

## Operational notes

- **The repository is public.** Workflow logs are readable by anyone. The
  pipeline never prints credentials or raw tokens, and GitHub masks secret
  values as `***`. Any diagnostic step that decodes token claims prints
  identifiers only.
- **Environment protection depends on repository visibility.** On the
  GitHub plan used for this repository, environment protection rules are
  enforced only for public repositories. Making the repository private again
  would stop enforcing the approval gate while AWS continued to trust the
  environment subject. The gate must be replaced before any visibility
  change.
- **Renaming the repository changes the pinned subject**, because the subject
  contains the repository name. The pinned identity in the Terraform
  configuration must be updated and applied from an administrator
  workstation, since the pipeline cannot authenticate until it matches.

## Scope

This document covers authentication, role scoping, and the GitHub Actions
primitives used to implement them. Drift detection and change-control rules
are documented in `drift.md`.
