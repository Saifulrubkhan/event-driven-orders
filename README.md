# Event-driven orders on AWS

A teaching project that accepts an order through an API. Saving that order
starts an event-driven workflow.

![Architecture](docs/architecture.drawio.png)

The diagram shows an earlier design. The flow below is the current API.

## Follow an order

1. A signed-in user sends `POST /orders` to API Gateway.
2. The orders Lambda validates the request and stores a `PENDING` order in
   DynamoDB. It returns the order ID immediately.
3. The DynamoDB stream, through an EventBridge pipe, sends an `OrderPlaced`
   event. Step Functions marks the order `PROCESSING`, simulates the steps,
   and marks it `COMPLETED` or `FAILED`.
4. The user can fetch that order with `GET /orders/{order_id}`.

## What I learned

- Use AWS SSO and Terraform to configure and manage cloud resources.
- Build a serverless API with API Gateway, Python Lambda functions and DynamoDB.
- Use Cognito login and user identities to protect access to orders.
- Connect a new order to Step Functions with a DynamoDB stream and an EventBridge pipe.
- Use IAM permissions so the API can only write and read its orders table.
- Monitor costs with AWS Budgets.

## Where to look

| File or folder | Purpose |
|---|---|
| `src/orders/handler.py` | Validate and create an order, or get the signed-in user's order |
| `terraform/api.tf` | API Gateway and orders table |
| `terraform/processing.tf` | Stream pipe, event bus, and workflow |
| `terraform/order-workflow.asl.json.tftpl` | Step Functions definition |
| `terraform/lambda.tf` | API Lambda function and permissions |
| `terraform/cognito.tf` | Cognito user pool and client |
| `terraform/budget.tf` | Account-wide budget alert |

## Deploy the backend

Configure AWS credentials first. The default region is `us-east-1`. Terraform
requires `alert_email` for budget notifications. Put it in an ignored
`terraform/terraform.tfvars` file, or pass `-var` when you apply.

```bash
cd terraform
cat > terraform.tfvars <<'EOF'
alert_email        = "you@example.com"
monthly_budget_usd = 20
EOF

terraform init
terraform validate
terraform plan
terraform apply
terraform output
```

If you use the `admin` AWS SSO profile, prefix AWS and Terraform commands with
`AWS_PROFILE=admin`. Review the plan before applying. Creating AWS resources can
incur charges; a budget alert does not stop spending.

Useful outputs after apply:

| Output | Use |
|---|---|
| `api_url` | Base URL for API calls |
| `public_cognito_user_pool_id` | Create a test user |
| `public_cognito_client_id` | Sign in and get an access token |
| `orders_table` | Inspect the stored order in DynamoDB |
| `processing_workflow` | Inspect Step Functions executions |

To remove everything later:

```bash
cd terraform
terraform destroy
```

## Check that it works

These steps create a Cognito user, place an order with `curl`, and confirm the
workflow updates the order status.

### 1. Load the Terraform outputs

```bash
cd terraform
API_URL="$(terraform output -raw api_url)"
POOL_ID="$(terraform output -raw public_cognito_user_pool_id)"
CLIENT_ID="$(terraform output -raw public_cognito_client_id)"
TABLE="$(terraform output -raw orders_table)"
WORKFLOW="$(terraform output -raw processing_workflow)"
REGION="$(terraform output -raw public_cognito_issuer | sed -n 's#https://cognito-idp\.\([^.]*\)\..*#\1#p')"
echo "$API_URL"
```

### 2. Create a test user and get an access token

Pick an email you control and a temporary password that meets Cognito rules
(upper, lower, number, and symbol).

```bash
EMAIL="demo@$(date +%s).example.com"
PASSWORD='Demo-Pass-123!'

aws cognito-idp admin-create-user \
  --user-pool-id "$POOL_ID" \
  --username "$EMAIL" \
  --user-attributes Name=email,Value="$EMAIL" Name=email_verified,Value=true \
  --message-action SUPPRESS \
  --region "$REGION"

aws cognito-idp admin-set-user-password \
  --user-pool-id "$POOL_ID" \
  --username "$EMAIL" \
  --password "$PASSWORD" \
  --permanent \
  --region "$REGION"

TOKEN="$(aws cognito-idp initiate-auth \
  --client-id "$CLIENT_ID" \
  --auth-flow USER_PASSWORD_AUTH \
  --auth-parameters USERNAME="$EMAIL",PASSWORD="$PASSWORD" \
  --region "$REGION" \
  --query 'AuthenticationResult.AccessToken' \
  --output text)"
echo "token length: ${#TOKEN}"
```

### 3. Create an order

```bash
CREATE="$(curl -sS -X POST "$API_URL/orders" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"items":[{"sku":"BOOK-1","quantity":1}]}')"
echo "$CREATE"
ORDER_ID="$(printf '%s' "$CREATE" | python3 -c 'import json,sys; print(json.load(sys.stdin)["order_id"])')"
echo "order_id=$ORDER_ID"
```

You should see HTTP body JSON with `"status": "PENDING"`.

### 4. Fetch the order and wait for the workflow

```bash
curl -sS "$API_URL/orders/$ORDER_ID" \
  -H "Authorization: Bearer $TOKEN"
echo

# Wait a few seconds, then fetch again. Status should become COMPLETED.
sleep 5
curl -sS "$API_URL/orders/$ORDER_ID" \
  -H "Authorization: Bearer $TOKEN"
echo
```

### 5. Confirm the event-driven path in AWS

```bash
aws dynamodb get-item \
  --table-name "$TABLE" \
  --key "{\"order_id\":{\"S\":\"$ORDER_ID\"}}" \
  --region "$REGION"

aws stepfunctions list-executions \
  --state-machine-arn "$(aws stepfunctions list-state-machines --region "$REGION" \
    --query "stateMachines[?name=='$WORKFLOW'].stateMachineArn | [0]" \
    --output text)" \
  --max-results 5 \
  --region "$REGION"
```

### 6. Optional failure path

```bash
CREATE_FAIL="$(curl -sS -X POST "$API_URL/orders" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"items":[{"sku":"FAIL-PAYMENT","quantity":1}]}')"
echo "$CREATE_FAIL"
FAIL_ID="$(printf '%s' "$CREATE_FAIL" | python3 -c 'import json,sys; print(json.load(sys.stdin)["order_id"])')"
sleep 5
curl -sS "$API_URL/orders/$FAIL_ID" -H "Authorization: Bearer $TOKEN"
echo
```

That order should end as `"status": "FAILED"` with `"failure_step": "payment"`.

| SKU | Simulated failure |
|---|---|
| `FAIL-RESERVE` | Reservation |
| `FAIL-PAYMENT` | Payment |
| `FAIL-SHIP` | Shipping |

## Demo limitations

API Gateway has a shared best-effort throttle, but no per-user rate limit;
neither is a spending cap. This is a demo, not a production-ready system. API
authentication does not restrict AWS principals that are separately allowed to
invoke Lambda directly. Only orders inserted after the DynamoDB stream is
enabled are processed; older pending orders are not backfilled.
