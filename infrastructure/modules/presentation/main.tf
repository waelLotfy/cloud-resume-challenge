terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "6.36.0"
      configuration_aliases = [aws.us_east_1] # the module receives this second provider from the root
    }
  }
}
# Presentation Tier Module
#
# Provisions the static-hosting resources for the resume website:
#   - S3 bucket (origin for static assets)
#   - CloudFront distribution (CDN)
#   - ACM certificate (TLS for the custom domain)
#
# This module does not reference other tiers directly. All cross-tier
# wiring happens in infrastructure/environments/prod/main.tf.

# aws_s3_bucket for static website assets
resource "aws_s3_bucket" "resume_site" {
  # The bucket name is NOT hardcoded.
  # It comes from the module input variable "bucket_name",
  # which the root module provides (prod, dev, staging, etc.)
  bucket = var.bucket_name
  tags   = var.tags
}

# --------------------------------------------------------------------
# Block ALL public access to the bucket (the security guard at the door)
# --------------------------------------------------------------------
resource "aws_s3_bucket_public_access_block" "resume_site_block" {
  # Attach this public-access-block to the bucket we just created.
  # It is as if assigning the security guard to the storage room.
  bucket = aws_s3_bucket.resume_site.id

  # Prevent anyone from making the bucket public using ACLs.
  # ACLs are an old permission system — we disable them completely.
  block_public_acls = true

  # Prevent bucket policies that try to make the bucket public.
  # Even if someone writes a policy that exposes the bucket,
  # this setting blocks it.
  block_public_policy = true

  # Ignore any ACLs that attempt to make objects public.
  # If someone tries to add a public ACL, Terraform/AWS will ignore it.
  ignore_public_acls = true

  # Do not allow this bucket to EVER become public.
  # This is the strongest protection — the bucket stays private forever.
  restrict_public_buckets = true
}

# Encrypt all objects at rest with S3-managed keys and explicitly block SSE-C
# (matching AWS S3's server-side default so Terraform detects zero drift).
resource "aws_s3_bucket_server_side_encryption_configuration" "resume_site_encryption" {
  bucket = aws_s3_bucket.resume_site.id

  rule {
    blocked_encryption_types = ["SSE-C"]

    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# The bucket owner owns every object; ACLs are disabled (already AWS's default).
resource "aws_s3_bucket_ownership_controls" "resume_site_ownership" {
  bucket = aws_s3_bucket.resume_site.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Origin Access Control - lets Cloudfront authenticate to the private bucket S3
resource "aws_cloudfront_origin_access_control" "resume_oac" {
  # A human‑readable name for the OAC. Appears in the AWS console.
  name = "resume-site-oac"

  description = "Origin Access Control for CloudFront to access S3 bucket"

  # Specifies that this OAC is used for an S3 origin.
  # CloudFront will use this identity when sending requests to S3.
  origin_access_control_origin_type = "s3"

  # Ensures CloudFront ALWAYS signs requests sent to S3.
  # Without signing, S3 would reject the request because the bucket is private.
  signing_behavior = "always"

  # Uses AWS Signature Version 4 (SigV4) for request signing.
  # This is the modern, secure signing protocol used across AWS.
  signing_protocol = "sigv4"
}

# --------------------------------------------------------------------
# The CloudFront distribution itself
# Global Content Delivery Network (CDN) to serve content over HTTPS from edge caches.
# --------------------------------------------------------------------
# AWS-managed cache policy: caches by URL only (no cookies, query strings or
# headers) and supports gzip and Brotli compression.
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

# Custom response headers policy: sets standard browser security headers
# (HSTS, nosniff, DENY framing, Referrer-Policy, XSS-Protection) plus a strict
# Content-Security-Policy permitting only same-origin assets and fetch() calls
# to the backend API Gateway endpoint.
resource "aws_cloudfront_response_headers_policy" "security_headers" {
  name    = "resume-site-security-headers"
  comment = "Security headers including Content-Security-Policy for the resume site"

  security_headers_config {
    content_security_policy {
      content_security_policy = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self' ${var.api_endpoint}; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
      override                = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }

    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      override                   = true
    }

    xss_protection {
      mode_block = true
      protection = true
      override   = true
    }
  }
}
resource "aws_cloudfront_distribution" "resume_cdn" {

  # The names the distribution answers to.
  aliases = local.site_names

  # The origin is the S3 bucket we created earlier.
  origin {
    domain_name = aws_s3_bucket.resume_site.bucket_regional_domain_name # Use the regional domain name for S3 (not the website endpoint)
    origin_id   = "s3-resume-site"                                      # Unique identifier for this origin within the distribution

    # Use the Origin Access Control we just created.
    origin_access_control_id = aws_cloudfront_origin_access_control.resume_oac.id # This tells CloudFront to use the OAC when accessing the S3 bucket, allowing it to authenticate and fetch private content.
  }

  # Default cache behavior for requests to the distribution.
  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD"]  # Only allow GET and HEAD requests to the distribution. Other methods (POST, PUT, DELETE) are not allowed for static content.
    cached_methods   = ["GET", "HEAD"]  # Only cache GET and HEAD requests. Other methods are not cached.
    target_origin_id = "s3-resume-site" # This must match the origin_id of the origin block

    viewer_protocol_policy = "redirect-to-https" # Redirect all HTTP requests to HTTPS for security.

    # Use AWS-managed cache policy and custom security headers (with CSP), with compression enabled.
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security_headers.id
    compress                   = true
  }

  # Map S3 403 (missing object with OAC) and 404 to a branded 404.html page
  # with HTTP 404 status instead of exposing raw S3 XML errors.
  custom_error_response {
    error_code            = 403
    response_code         = 404
    response_page_path    = "/404.html"
    error_caching_min_ttl = 60
  }

  custom_error_response {
    error_code            = 404
    response_code         = 404
    response_page_path    = "/404.html"
    error_caching_min_ttl = 60
  }


  viewer_certificate {
    # Use the validated certificate, so it is only attached once it is issued.
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }


  enabled             = true                                      # Activates the distribution upon deployment (set to false to stage without enabling traffic)
  is_ipv6_enabled     = true                                      # Enable IPv6 support for the distribution, as setting it to true makes the distribution also reachable over IPv6, so visitors on IPv6-only networks (increasingly common on mobile carriers) can reach the resume.
  comment             = "CloudFront distribution for resume site" # A human-readable comment for the distribution, useful for identifying it in the AWS console.
  default_root_object = "index.html"                              # The object returned when a user requests the root domain URL (e.g., example.com/)
  price_class         = "PriceClass_100"                          # Use the lowest-cost edge locations (US, Canada, Europe)


  restrictions {
    geo_restriction {
      restriction_type = "none" # No geographic restrictions; the distribution is accessible from anywhere in the world.
    }
  }

  tags = var.tags # Apply tags to the distribution for cost allocation and resource management. The tags are provided via the module input variable "tags", which allows the root module to define them.
}

# --------------------------------------------------------------------
# Bucket policy: allow ONLY this specific CloudFront distribution to read objects
# --------------------------------------------------------------------
data "aws_iam_policy_document" "resume_site_bucket_policy" {
  # Allow CloudFront, and only this distribution, to read the site files.
  statement {
    sid       = "AllowCloudFrontServicePrincipal"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.resume_site.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.resume_cdn.arn]
    }
  }

  # Refuse any request to this bucket that is not sent over HTTPS.
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.resume_site.arn,
      "${aws_s3_bucket.resume_site.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "resume_site_cf_policy" {
  bucket = aws_s3_bucket.resume_site.id
  policy = data.aws_iam_policy_document.resume_site_bucket_policy.json

  # Apply the public access block first, so a fresh build cannot hit an ordering race.
  depends_on = [aws_s3_bucket_public_access_block.resume_site_block]
}
# ============================================================
# Custom domain: certificate, validation, and DNS records.
# ============================================================

locals {
  # Both names serve the same site.
  site_names = [var.domain_name, "www.${var.domain_name}"]

  # One alias record per name and per record type (A for IPv4, AAAA for IPv6).
  alias_records = {
    for pair in setproduct(local.site_names, ["A", "AAAA"]) :
    "${pair[0]}-${pair[1]}" => { name = pair[0], type = pair[1] }
  }
}

# The existing hosted zone, created when the domain was registered.
# Terraform only READS it and manages records inside it, so it can never delete the zone.
data "aws_route53_zone" "site" {
  zone_id = var.hosted_zone_id
}

# The certificate. It must be in us-east-1 for CloudFront.
resource "aws_acm_certificate" "site" {
  provider                  = aws.us_east_1
  domain_name               = var.domain_name
  subject_alternative_names = ["www.${var.domain_name}"]
  validation_method         = "DNS"
  tags                      = var.tags

  # Create the replacement before removing the old one if it ever changes.
  lifecycle {
    create_before_destroy = true
  }
}

# The validation records ACM asks for, one per name on the certificate.
resource "aws_route53_record" "certificate_validation" {
  for_each = {
    for dvo in aws_acm_certificate.site.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  allow_overwrite = true
  zone_id         = data.aws_route53_zone.site.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
}

# Waits until ACM has validated the records and issued the certificate.
resource "aws_acm_certificate_validation" "site" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for record in aws_route53_record.certificate_validation : record.fqdn]
}

# Alias records: point both names at the CloudFront distribution.
# Queries for alias records that point at CloudFront are free.
resource "aws_route53_record" "site_alias" {
  for_each = local.alias_records

  zone_id = data.aws_route53_zone.site.zone_id
  name    = each.value.name
  type    = each.value.type

  alias {
    name                   = aws_cloudfront_distribution.resume_cdn.domain_name
    zone_id                = aws_cloudfront_distribution.resume_cdn.hosted_zone_id
    evaluate_target_health = false
  }
}