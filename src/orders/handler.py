import json
import os
import uuid
from datetime import datetime, timezone
from decimal import Decimal

import boto3

table = boto3.resource("dynamodb").Table(os.environ["ORDERS_TABLE"])
VISIBLE = {
    "#id": "order_id",
    "#created": "created_at",
    "#status": "status",
    "#items": "items",
    "#failure": "failure_step",
}
FAILURES = {"FAIL-RESERVE": "reserve", "FAIL-PAYMENT": "payment", "FAIL-SHIP": "shipping"}


def default(value):
    # DynamoDB returns numbers as Decimal, which json can't serialise.
    if isinstance(value, Decimal):
        return int(value) if value == value.to_integral_value() else float(value)
    raise TypeError


def response(status, body):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body, default=default),
    }


def customer_id(event):
    claims = (((event.get("requestContext") or {}).get("authorizer") or {}).get("jwt") or {}).get("claims") or {}
    sub = claims.get("sub")
    return sub if isinstance(sub, str) and sub else None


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


def create_order(event, owner):
    try:
        payload = json.loads(event.get("body") or "")
    except json.JSONDecodeError:
        return response(400, {"error": "Body must be valid JSON"})

    error = validate(payload)
    if error:
        return response(400, {"error": error})

    items = [{"sku": item["sku"].strip(), "quantity": item["quantity"]} for item in payload["items"]]
    skus = {item["sku"] for item in items}
    order = {
        "order_id": str(uuid.uuid4()),
        "owner_sub": owner,
        "items": items,
        "status": "PENDING",
        "created_at": datetime.now(timezone.utc).isoformat(),
        # The stream pipe copies this into the OrderPlaced event. It is not returned by GET.
        "simulate_failure": next((step for sku, step in FAILURES.items() if sku in skus), "none"),
    }
    table.put_item(Item=order)
    return response(202, {"order_id": order["order_id"], "status": order["status"]})


def get_order(event, owner):
    order_id = (event.get("pathParameters") or {}).get("order_id")
    if not order_id:
        return response(400, {"error": "order_id is required"})

    item = table.get_item(
        Key={"order_id": order_id},
        ProjectionExpression=", ".join(VISIBLE) + ", #owner",
        ExpressionAttributeNames={**VISIBLE, "#owner": "owner_sub"},
    ).get("Item")
    if not item or item.pop("owner_sub", None) != owner:
        return response(404, {"error": "Order not found"})
    return response(200, item)


def handler(event, context):
    owner = customer_id(event)
    if not owner:
        return response(401, {"error": "Authentication required"})
    if event.get("routeKey") == "GET /orders/{order_id}":
        return get_order(event, owner)
    return create_order(event, owner)
