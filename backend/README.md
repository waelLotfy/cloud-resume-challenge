# Backend (Logic Tier)

Python 3.12 AWS Lambda functions backing the HTTP API Gateway defined in `infrastructure/modules/logic`.

## Structure

```text
backend/
├── functions/
│   ├── get_visitor_count/         # GET /visitorCount (read-only: dynamodb:GetItem)
│   │   ├── __init__.py
│   │   └── handler.py
│   └── increment_visitor_count/   # POST /visitorCount/increment (write-only: dynamodb:UpdateItem)
│       ├── __init__.py
│       └── handler.py
├── shared/
└── requirements.txt
```

## Deployment

Lambda packages are built and deployed exclusively through Terraform (`archive_file` + `aws_lambda_function.source_code_hash`) via `.github/workflows/backend-deploy.yml` (see [`docs/decisions/002-lambda-code-deployed-only-through-terraform.md`](../docs/decisions/002-lambda-code-deployed-only-through-terraform.md)).

## Testing

- Offline unit tests (mocked DynamoDB, no AWS credentials): [`tests/unit/`](../tests/unit)
- Live API integration and contract tests: [`tests/integration/`](../tests/integration)
