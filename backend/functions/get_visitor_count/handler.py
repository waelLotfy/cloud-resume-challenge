"""
This function backs the GET /visitorCount API Gateway route in the logic tier
(infrastructure/modules/logic) and reads the DynamoDB table in the
data tier (infrastructure/modules/data).
"""

# ============================================================
# Lambda: GetVisitorCount (read-only)
# Triggered by: GET /visitorCount (via API Gateway)
# Permissions: this function's IAM role allows ONLY dynamodb:GetItem
# ============================================================
import json
import logging
import os
import boto3

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)

# boto3.resource("dynamodb") gives a higher-level, more Pythonic
# interface than boto3.client("dynamodb") - we work with a Table
# object instead of raw low-level API calls.
dynamodb = boto3.resource("dynamodb")  # Create a DynamoDB resource object

# The table name is NOT hardcoded. It comes from an environment
# variable set on the Lambda function itself (in Terraform), so
# the same code works unchanged across environments (prod/dev/etc).
TABLE_NAME = os.environ["TABLE_NAME"]  # Get the table name from the environment variable
table = dynamodb.Table(TABLE_NAME)  # Get the DynamoDB table object

# Headers returned with every response (success or error).
# CORS is configured on the API itself (Terraform, modules/logic), which adds
# the Access-Control-Allow-Origin header; none is set here.
# Cache-Control: no-store is included even on this READ endpoint,
# not because a bug exists today, but because the underlying value
# changes on every write - any future caching layer (browser,
# proxy, CDN) added later must never serve a stale count here either.
RESPONSE_HEADERS = {
    "Content-Type": "application/json", # Set the content type to JSON
    "Cache-Control": "no-store", # Do not cache the response
}


def lambda_handler(event, context):
    try:
        # GetItem fetches exactly one item by its key.
        # "id" here must match the hash_key name defined in Terraform.
        response = table.get_item(Key={"id": "visitor_count"}) # Get the item with id "visitor_count"

        # If the item doesn't exist yet (e.g. very first request ever,
        # before any increment has happened), default to 0 instead of
        # crashing on a missing "Item" key.
        visitor_count = response.get("Item", {}).get("count", 0) # Get the visitor count, default to 0 if not found

        # DynamoDB returns numbers as Decimal, not int.
        # json.dumps() cannot serialize Decimal directly - convert first.
        visitor_count = int(visitor_count) # Convert the visitor count to an integer

        # Return a successful response with the visitor count
        return {
            "statusCode": 200, # HTTP status code 200 OK
            "headers": RESPONSE_HEADERS, # Include RESPONSE headers
            "body": json.dumps({"visitorCount": visitor_count}), # Return the visitor count as JSON
        }
    except Exception:
        # Anything unexpected (permissions issue, malformed data, etc.)
        # gets logged via Python's logging module to CloudWatch, and we
        # return a generic 500 rather than leaking internal error details.
        logger.exception("Error getting visitor count")
        return {
            "statusCode": 500,
            "headers": RESPONSE_HEADERS,
            "body": json.dumps({"error": "Could not retrieve visitor count."}),
        }
