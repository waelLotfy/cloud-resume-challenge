# Input variables for the presentation module (S3, CloudFront, ACM).
#


#
variable "bucket_name" {
  description = "The name of the S3 bucket for static website assets."
  type        = string
}

variable "tags" {
  description = "A map of tags to apply to resources."
  type        = map(string)
  default     = {}
}

variable "domain_name" {
  description = "The site's domain name, for example wael-amr.com. The www. version is added automatically."
  type        = string
}

variable "hosted_zone_id" {
  description = "ID of the existing Route 53 hosted zone for the domain."
  type        = string
}

variable "api_endpoint" {
  description = "Base HTTPS URL of the backend HTTP API, permitted in the CloudFront Content-Security-Policy connect-src directive."
  type        = string
}

