import json
import os
import uuid
from datetime import datetime, timezone

import boto3

table = boto3.resource("dynamodb").Table(os.environ["ORDERS_TABLE"])


def response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }


def validate(payload):
    if not isinstance(payload, dict):
        return "Body must be a JSON object"
    items = payload.get("items")
    if not isinstance(items, list) or not items:
        return "items must be a non-empty list"
    for item in items:
        if not isinstance(item, dict) or not isinstance(item.get("sku"), str) or not item["sku"].strip():
            return "each item needs a sku"
        qty = item.get("quantity")
        if not isinstance(qty, int) or isinstance(qty, bool) or qty < 1:
            return "each item needs a quantity of 1 or more"
    return None


def handler(event, context):
    claims = (((event.get("requestContext") or {}).get("authorizer") or {}).get("jwt") or {}).get("claims") or {}
    customer_id = claims.get("sub")
    if not isinstance(customer_id, str) or not customer_id:
        return response(401, {"error": "Authentication required"})

    try:
        payload = json.loads(event.get("body") or "")
    except json.JSONDecodeError:
        return response(400, {"error": "Body must be valid JSON"})

    error = validate(payload)
    if error:
        return response(400, {"error": error})

    order = {
        "order_id": str(uuid.uuid4()),
        "customer_id": customer_id,
        "owner_sub": customer_id,
        "items": [{"sku": i["sku"].strip(), "quantity": i["quantity"]} for i in payload["items"]],
        "status": "PENDING",
        "created_at": datetime.now(timezone.utc).isoformat(),
    }

    table.put_item(Item=order, ConditionExpression="attribute_not_exists(order_id)")
    return response(202, {"order_id": order["order_id"], "status": order["status"]})
