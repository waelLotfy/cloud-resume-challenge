# Import existing Lambda CloudWatch log groups (created automatically by AWS
# on first invocation) into Terraform state so their retention and tags are
# managed without destroying existing log data.

import {
  to = module.logic.aws_cloudwatch_log_group.get_visitor_count
  id = "/aws/lambda/get-visitor-count"
}

import {
  to = module.logic.aws_cloudwatch_log_group.increment_visitor_count
  id = "/aws/lambda/increment-visitor-count"
}
