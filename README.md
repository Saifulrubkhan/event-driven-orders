# Event-driven orders on AWS

A teaching project that accepts an order through an API and processes it
asynchronously. The frontend is a separate project.

![Architecture](docs/architecture.drawio.png)

The diagram shows the broader planned architecture; the flow below describes
the current implementation.

## Follow an order

1. A user signs in with Cognito and sends `POST /orders` to API Gateway.
2. The create-order Lambda validates the request and stores a `PENDING` order
   in DynamoDB. It returns immediately with the order ID.
3. A DynamoDB stream invokes the publisher Lambda, which sends an
   `OrderPlaced` event to EventBridge.
4. EventBridge starts a Step Functions workflow. It changes the order to
   `PROCESSING`, simulates reservation, payment and shipping, then marks the
   order `COMPLETED` or `FAILED`.
5. The user can retrieve the order with `GET /orders/{order_id}` or list their
   orders with `GET /orders`.

Inventory, payment, shipping, refunds and stock release are **simulated**. No
real stock, money or shipments are affected.

## What I learned

- Use AWS SSO and Terraform to configure and manage cloud resources.
- Build a serverless API with API Gateway, Python Lambda functions and DynamoDB.
- Use Cognito login and user identities to protect access to orders.
- Connect services asynchronously with DynamoDB Streams and EventBridge.
- Model an order workflow and simulated compensation with Step Functions.
- Use IAM permissions, CloudWatch alarms and an SQS failure queue.
- Query a DynamoDB index for a user's orders and paginate the results.
- Test locally with simulated AWS responses and monitor costs with AWS Budgets.

## Where to look

| File or folder | Purpose |
|---|---|
| `src/create_order/handler.py` | Validate and create an order |
| `src/get_order/handler.py` | Get or list the signed-in user's orders |
| `src/publish_order/handler.py` | Publish new orders to EventBridge |
| `terraform/api.tf` | API Gateway and orders table |
| `terraform/lambda.tf` | API Lambda functions and permissions |
| `terraform/cognito.tf` | Cognito user pools and clients |
| `terraform/processing.tf` | Stream, event bus and workflow resources |
| `terraform/order-workflow.asl.json.tftpl` | Step Functions workflow definition |
| `terraform/budget.tf` | Account-wide budget alert |
| `tests/` | Local-only tests using simulated AWS responses (not tracked by Git) |

## Run the tests

```bash
python3.13 -m unittest discover -s tests
```

These tests are ignored by Git and are not included in a clone of the
repository. They do not deploy resources or verify a live AWS integration.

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
not a value in the request body, is used for ownership.

`GET /orders` returns up to 20 orders and a `next_token` for the next page; pass
it back as the `next_token` query parameter.
The DynamoDB index is eventually consistent, so new orders may take a short
time to appear. Orders created without a verified owner are not accessible
through this API.

For local frontend development, Cognito's callback is
`http://localhost:3000/callback` and API CORS allows `http://localhost:3000`.
Before deploying the frontend, register its HTTPS callback and update the
allowed origin. Vite configuration must not contain secrets.

The API uses the public Cognito pool; users from the retained administrator
pool must register again. Existing orders without an owner need a separate
ownership migration. Optional TOTP MFA requires a frontend enrollment flow.

## Try failures

Create an order with one of these SKUs:

| SKU | Simulated failure |
|---|---|
| `FAIL-RESERVE` | Reservation |
| `FAIL-PAYMENT` | Payment, followed by stock release |
| `FAIL-SHIP` | Shipping, followed by refund and stock release |

See the Step Functions execution history for the simulated steps. Only orders
inserted after the DynamoDB stream is enabled are processed; older pending
orders are not backfilled.

## Demo limitations

Delivery failures go to an SQS queue. CloudWatch alarms exist for queued
failures and failed or timed-out workflows, but do not send notifications.
There is no automatic replay or recovery for an order stuck in `PROCESSING`.
Stream records expire, so inspect failures promptly. API Gateway also has a
shared best-effort throttle, but no per-user rate limit; neither is a spending
cap. This is a demo, not a production-ready system. API authentication does
not restrict AWS principals that are separately allowed to invoke Lambda
directly.
