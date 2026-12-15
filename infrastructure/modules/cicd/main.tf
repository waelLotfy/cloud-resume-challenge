terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.36.0"
    }
  }
}

# Used to build ACM certificate and CloudWatch log group ARNs.
data "aws_caller_identity" "current" {}

locals {
  # Include both the bare log-group ARN (required by TagResource / UntagResource /
  # ListTagsForResource) and the :* suffix form (evaluated by log-group lifecycle actions).
  cloudwatch_log_group_arns = flatten([
    for name in var.cloudwatch_log_group_names : [
      "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:${name}",
      "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:${name}:*",
    ]
  ])
}
# ============================================================
# Fetch GitHub's current TLS certificate thumbprint - required
# by AWS to verify that OIDC tokens are genuinely signed by
# GitHub's identity provider, not forged.
# ============================================================
data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# ============================================================
# Register GitHub's OIDC provider as a trusted identity source.
# Note: an AWS account can only have ONE OIDC provider per issuer
# URL. If this project ever shares an account with another
# GitHub-connected project, this resource would already exist
# and should be imported rather than recreated.
# ============================================================
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"                  # The issuer URL for GitHub's OIDC provider.This is GitHub's OIDC service.
  client_id_list  = ["sts.amazonaws.com"]                                          # The only client ID that AWS supports for OIDC providers. STS is the AWS service that issues temporary credentials when GitHub assumes your deployment role.
  thumbprint_list = [data.tls_certificate.github.certificates[0].sha1_fingerprint] # GitHub's current TLS certificate thumbprint, fetched above

  tags = var.tags

}

# ============================================================
# Trust policy: WHO can assume this role. Restricted to tokens
# whose claims prove they came from this exact repository and
# the configured GitHub Environment - not any workflow or branch.
# ============================================================
data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"                                  # The principal type is "Federated" for OIDC providers.
      identifiers = [aws_iam_openid_connect_provider.github.arn] # The ARN of the OIDC provider we just created. This tells AWS that tokens issued by this provider are allowed to assume the role.
    }

    # The audience claim - always "sts.amazonaws.com" for this use case.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # The subject claim - exact StringEquals match on the immutable
    # repository identity and the prod GitHub Environment.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      # Only jobs that declare `environment: prod` can assume this write-capable role.
      # The environment's required reviewer therefore gates AWS access itself,
      # not just the workflow file.
      values = ["repo:${var.github_repo_immutable}:environment:${var.github_environment}"]
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name               = "github-actions-cloud-resume-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = var.tags
}

# ============================================================
# Permissions policy - service-scoped, not per-action.
# Broader than the Lambda execution roles elsewhere in this
# project, deliberately: this role only ever runs reviewed
# Terraform code, gated behind manual approval - a different
# risk profile than code reachable by public internet traffic.
# ============================================================
data "aws_iam_policy_document" "github_actions_permissions" {
  # Terraform state bucket access.
  statement {
    sid    = "StateBucketAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:ListBucket",
      "s3:DeleteObject", # required to release the lock file
    ]
    resources = [
      var.state_bucket_arn,
      "${var.state_bucket_arn}/*",
    ]
  }

  # Resume bucket: the bucket's own settings (policy, public-access block, tags)
  # plus its objects. Scoped to this one bucket. Replaces ResumeBucketAccess.
  statement {
    sid       = "ResumeBucketAccess"
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = [var.resume_bucket_arn, "${var.resume_bucket_arn}/*"]
  }

  # CloudFront: the distribution and its origin access control. Replaces CloudFrontAccess.
  statement {
    sid       = "CloudFrontAccess"
    effect    = "Allow"
    actions   = ["cloudfront:*"]
    resources = [var.cloudfront_distribution_arn, var.cloudfront_oac_arn]
  }

  # CloudFront response headers policies: AWS CloudFront does not support
  # resource-level ARN scoping on ResponseHeadersPolicy API actions, so only
  # these six specific actions are granted on "*".
  statement {
    sid    = "ManageCloudFrontResponseHeadersPolicies"
    effect = "Allow"
    actions = [
      "cloudfront:CreateResponseHeadersPolicy",
      "cloudfront:DeleteResponseHeadersPolicy",
      "cloudfront:GetResponseHeadersPolicy",
      "cloudfront:GetResponseHeadersPolicyConfig",
      "cloudfront:ListResponseHeadersPolicies",
      "cloudfront:UpdateResponseHeadersPolicy",
    ]
    resources = ["*"]
  }

  # DynamoDB table management.
  statement {
    sid    = "DynamoDBTableAccess"
    effect = "Allow"
    actions = [
    "dynamodb:*"]
    resources = [var.dynamodb_table_arn]
  }

  # Lambda function management, scoped to this project's two functions.
  statement {
    sid    = "LambdaFunctionAccess"
    effect = "Allow"
    actions = [
    "lambda:*"]
    resources = var.lambda_function_arns
  }

  # API Gateway: management actions use arn:aws:apigateway ARNs, not execute-api.
  # The /tags/* entry covers tagging operations. Replaces APIGatewayAccess.
  statement {
    sid     = "APIGatewayAccess"
    effect  = "Allow"
    actions = ["apigateway:*"]
    resources = [
      var.api_gateway_arn,
      "${var.api_gateway_arn}/*",
      "arn:aws:apigateway:${var.aws_region}::/tags/*",
    ]
  }

  # IAM: manage the two Lambda execution roles only, including updates and listings
  # Terraform performs. The CI roles themselves are deliberately excluded.
  # Replaces ManageLambdaExecutionRoles.
  statement {
    sid    = "ManageLambdaExecutionRoles"
    effect = "Allow"
    actions = [
      "iam:GetRole", "iam:CreateRole", "iam:DeleteRole", "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
      "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy",
      "iam:ListRolePolicies", "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = var.lambda_execution_role_arns
  }

  # PassRole: required specifically because creating/updating a
  # Lambda function with an execution role requires explicit
  # permission to hand that role to the Lambda SERVICE - this is
  # separate from managing the role itself, above.
  statement {
    sid    = "PassLambdaExecutionRoles"
    effect = "Allow"
    actions = [
    "iam:PassRole"]
    resources = var.lambda_execution_role_arns

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  # Route 53: manage records in this one hosted zone only. The zone itself is
  # not managed by Terraform, so zone-level actions such as deleting it are
  # deliberately not granted.
  statement {
    sid    = "ManageDnsRecords"
    effect = "Allow"
    actions = [
      "route53:GetHostedZone",
      "route53:ListTagsForResource",
      "route53:ListResourceRecordSets",
      "route53:ChangeResourceRecordSets",
    ]
    resources = ["arn:aws:route53:::hostedzone/${var.hosted_zone_id}"]
  }

  # Record changes are applied asynchronously; Terraform polls the change until it completes.
  statement {
    sid       = "ReadDnsChangeStatus"
    effect    = "Allow"
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }

  # Certificates used by CloudFront must live in us-east-1, whatever region
  # the rest of the stack uses.
  statement {
    sid       = "ManageCloudFrontCertificates"
    effect    = "Allow"
    actions   = ["acm:*"]
    resources = ["arn:aws:acm:us-east-1:${data.aws_caller_identity.current.account_id}:certificate/*"]
  }

  # These two cannot be limited to a specific certificate: a new certificate
  # has no ARN yet, and listing is account-wide.
  statement {
    sid       = "RequestAndListCertificates"
    effect    = "Allow"
    actions   = ["acm:RequestCertificate", "acm:ListCertificates"]
    resources = ["*"]
  }

  # CloudWatch Logs: lifecycle, retention, and tagging scoped strictly to the
  # three project log groups (two Lambda functions + API Gateway access logs).
  statement {
    sid    = "ManageCloudWatchLogGroups"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource",
      "logs:ListTagsLogGroup",
    ]
    resources = local.cloudwatch_log_group_arns
  }

  # CloudWatch Logs: account-wide log delivery, resource policy, and describe
  # actions required by API Gateway HTTP API access logging and Terraform
  # log-group lookups. Per AWS IAM Service Authorization Reference, none of
  # these actions support single-log-group ARN scoping.
  statement {
    sid    = "ManageApiGatewayLogDelivery"
    effect = "Allow"
    actions = [
      "logs:CreateLogDelivery",
      "logs:GetLogDelivery",
      "logs:UpdateLogDelivery",
      "logs:DeleteLogDelivery",
      "logs:ListLogDeliveries",
      "logs:PutResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_actions_permissions" {
  name   = "github-actions-deploy-permissions"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.github_actions_permissions.json
}

# ============================================================
# NEW: trust policy for the plan-only role. The subject claim
# shape for a pull_request event is DIFFERENT from a push event -
# there is no branch reference, since a PR can come from any
# branch. This is a SEPARATE trust policy, not a modification of
# the existing one, specifically so the deploy role (which has
# real write access) can never be assumed by a PR-triggered run.
# ============================================================
data "aws_iam_policy_document" "github_actions_plan_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn] # Reuses the SAME provider - only one OIDC provider per issuer is allowed per account
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # The pull_request subject shape - no branch, unlike the push-based role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      # StringEquals with a list matches if ANY entry matches (logical OR).
      values = ["repo:${var.github_repo_immutable}:pull_request",
        "repo:${var.github_repo_immutable}:ref:refs/heads/${var.github_branch}",
      ]
    }
  }
}

resource "aws_iam_role" "github_actions_plan" {
  name               = "github-actions-cloud-resume-plan"
  assume_role_policy = data.aws_iam_policy_document.github_actions_plan_trust.json
  tags               = var.tags
}

# AWS-managed, strictly read-only across the whole account. Broad
# in scope, but contains NO write, delete, or mutate actions of
# any kind - chosen deliberately over a hand-enumerated action
# list, which would be fragile against future resource types and
# still carry real risk if it ever included even one write action
# by mistake. Since this role is assumable by untrusted PR code,
# "cannot mutate anything, full stop" is the property that matters.
resource "aws_iam_role_policy_attachment" "github_actions_plan_read_only" {
  role       = aws_iam_role.github_actions_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# The one necessary exception to "read-only": terraform plan still
# acquires and releases the S3 native lock during its run. Scoped
# to ONLY the lock file object, not the real state file's content -
# this role can never overwrite or delete actual state.
data "aws_iam_policy_document" "github_actions_plan_lock_access" {
  statement {
    sid    = "StateLockFileAccess"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${var.state_bucket_arn}/${var.state_lock_key}"]
  }
}

resource "aws_iam_role_policy" "github_actions_plan_lock_access" {
  name   = "github-actions-plan-lock-access"
  role   = aws_iam_role.github_actions_plan.id
  policy = data.aws_iam_policy_document.github_actions_plan_lock_access.json
}

# ============================================================
# Frontend deploy role: assumed by the frontend deploy workflow on pushes
# to main. Deliberately NOT the Terraform deploy role: it can only publish
# site files and manage cache invalidations. It cannot change any
# infrastructure.
# ============================================================

data "aws_iam_policy_document" "github_actions_frontend_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Pushes to the configured branch only, pinned to the immutable repo identity.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo_immutable}:ref:refs/heads/${var.github_branch}"]
    }
  }
}

resource "aws_iam_role" "github_actions_frontend" {
  name               = "github-actions-cloud-resume-frontend"
  assume_role_policy = data.aws_iam_policy_document.github_actions_frontend_trust.json
  tags               = var.tags
}

data "aws_iam_policy_document" "github_actions_frontend_permissions" {
  # aws s3 sync lists the bucket to decide what to upload or delete.
  statement {
    sid       = "ListResumeBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.resume_bucket_arn]
  }

  # Upload changed files and delete removed ones - objects only, no bucket-level settings.
  statement {
    sid       = "PublishSiteFiles"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.resume_bucket_arn}/*"]
  }

  # Clear the cache, wait for it to finish, and look up the site address.
  statement {
    sid    = "InvalidateCache"
    effect = "Allow"
    actions = [
      "cloudfront:CreateInvalidation",
      "cloudfront:GetInvalidation",
    ]
    resources = [var.cloudfront_distribution_arn]
  }
}

resource "aws_iam_role_policy" "github_actions_frontend_permissions" {
  name   = "github-actions-frontend-permissions"
  role   = aws_iam_role.github_actions_frontend.id
  policy = data.aws_iam_policy_document.github_actions_frontend_permissions.json
}
