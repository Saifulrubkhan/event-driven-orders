# Event-driven orders on AWS

A teaching project that accepts an order through an API and lets the
signed-in user fetch it. The frontend is a separate project.

![Architecture](docs/architecture.drawio.png)

The diagram shows an earlier design. The flow below is the current API.

## Follow an order

1. A user signs in with Cognito and sends `POST /orders` to API Gateway.
2. The orders Lambda validates the request and stores a `PENDING` order in
   DynamoDB. It returns immediately with the order ID.
3. The user retrieves that order with `GET /orders/{order_id}`.

## What I learned

- Use AWS SSO and Terraform to configure and manage cloud resources.
- Build a serverless API with API Gateway, Python Lambda functions and DynamoDB.
- Use Cognito login and user identities to protect access to orders.
- Use IAM permissions so the API can only write and read its orders table.
- Monitor costs with AWS Budgets.

## Where to look

| File or folder | Purpose |
|---|---|
| `src/orders/handler.py` | Validate and create an order, or get the signed-in user's order |
| `terraform/api.tf` | API Gateway and orders table |
| `terraform/lambda.tf` | API Lambda function and permissions |
| `terraform/cognito.tf` | Cognito user pool and client |
| `terraform/budget.tf` | Account-wide budget alert |

## Deploy the backend

Configure AWS credentials first. The default region is `us-east-1`; Terraform
also requires `alert_email` for budget notifications. You can provide it when
prompted or in an ignored `terraform/terraform.tfvars` file.

```bash
cd terraform
terraform init
terraform validate
terraform plan
terraform apply
terraform output
```

If you use the `admin` AWS SSO profile, prefix AWS and Terraform commands with
`AWS_PROFILE=admin`. Review the plan before applying. Creating AWS resources can
incur charges; a budget alert does not stop spending.
Make sure Terraform is using the correct state. If a plan proposes creating
resources that already exist, do not apply it until the state is investigated.
For an existing deployment, removing the per-user limiter means the plan will
propose deleting its DynamoDB table and IAM policies. Coordinate the backend
and frontend updates: older frontend versions send an unsupported header.

## Try the API

Configure the separate frontend with the API endpoint and public Cognito
issuer and client ID from Terraform outputs. It must use Cognito's
authorization code flow with PKCE S256, validate a random `state`, and request
the `openid` and `aws.cognito.signin.user.admin` scopes. Cognito does not
enforce PKCE for the client. Send the access token as
`Authorization: Bearer <token>`:

```json
{"items":[{"sku":"BOOK-1","quantity":2}]}
```

Send this body to `POST /orders`. Every submission creates a new order: retrying
after a timeout may create a duplicate. The authenticated user's Cognito `sub`,
not a value in the request body, is used for ownership. Fetch that order with
`GET /orders/{order_id}`. Orders created without a verified owner are not
accessible through this API.

For local frontend development, Cognito's callback is
`http://localhost:3000/callback` and API CORS allows `http://localhost:3000`.
Before deploying the frontend, register its HTTPS callback and update the
allowed origin. Vite configuration must not contain secrets.

The API uses the public Cognito pool. Existing orders without an owner need a separate
ownership migration. Optional TOTP MFA requires a frontend enrollment flow.

## Demo limitations

API Gateway has a shared best-effort throttle, but no per-user rate limit; neither
is a spending cap. This is a demo, not a production-ready system. API authentication
does not restrict AWS principals that are separately allowed to invoke Lambda
directly. An order stays `PENDING`; nothing updates it after it is created.
