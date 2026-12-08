# Event driven order system on AWS

A serverless backend that takes an order in milliseconds, then processes it in the background: reserve stock, charge payment, ship. If a later step fails, the workflow undoes the earlier ones, so a customer is never charged for an order that can't ship.

Everything is built with Terraform and deployed by GitHub Actions. Running it costs close to nothing.

![Architecture](docs/architecture.drawio.png)

> This image is also the editable diagram. Open it with the draw.io extension in VS Code or at app.diagrams.net.

## How an order flows

1. The customer sends `POST /orders` to API Gateway.
2. The **Create order** function checks the request, saves it once (an idempotency key stops duplicates when the customer clicks twice), and returns `202 Accepted` right away.
3. It publishes an `OrderPlaced` event to EventBridge.
4. EventBridge starts the **Step Functions** workflow: reserve stock, then charge payment, then ship.
5. If shipping fails, the workflow refunds the payment and releases the stock. This is the saga pattern.
6. The result goes to an SQS queue, and a function sends the notification. Messages that fail 3 times move to a dead letter queue, which raises a CloudWatch alarm and emails me.
7. The customer can check progress any time with `GET /orders/{id}`.

## What this project shows

| Skill | Where to look |
|---|---|
| Event driven design | EventBridge bus and rules |
| Workflow with undo steps (saga) | Step Functions definition |
| Safe retries (idempotency) | Create order function |
| Failure handling | SQS dead letter queue and replay script |
| Container images on Lambda | Ship order function |
| Infrastructure as code | `terraform/` |
| CI/CD with no stored AWS keys | GitHub Actions with OIDC |
| Observability | X-Ray traces, CloudWatch dashboard and alarms |
| Cost awareness | Budget alert from day one, cost section below |

## Build progress

- [x] **Step 1:** project setup, architecture diagram, $20 budget alert ([guide](docs/steps/01-setup.md))
- [ ] **Step 2:** orders API (API Gateway, two Lambda functions, DynamoDB, idempotency)
- [ ] **Step 3:** EventBridge bus and the Step Functions workflow with undo steps
- [ ] **Step 4:** notifications queue, dead letter queue and a replay script
- [ ] **Step 5:** ship order as a container image, plus the GitHub Actions pipeline with OIDC
- [ ] **Step 6:** tracing, dashboard, alarms, load test and the final write up

## Repository layout

```
event-driven-orders/
  docs/
    architecture.drawio.png   architecture diagram (image you can also edit)
    steps/                build guide, one file per step
  terraform/              all AWS infrastructure
  src/                    Lambda function code (from step 2)
```

## Cost

| Item | Expected monthly cost |
|---|---|
| Lambda, API Gateway, DynamoDB, SQS, EventBridge | Free tier for demo traffic |
| Step Functions | Free tier covers 4,000 state changes a month |
| CloudWatch alarms and dashboard | Under $1 |
| AWS Budgets | Free (first 2 budgets) |

Nothing in this design charges by the hour, so leaving it deployed costs almost nothing.

## Author

Saiful Khan, DevOps and AWS engineer. [khansaiful.com](https://khansaiful.com)
