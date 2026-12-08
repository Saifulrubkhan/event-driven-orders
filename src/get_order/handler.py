import base64
import binascii
import json
import os
from decimal import Decimal

import boto3

table = boto3.resource("dynamodb").Table(os.environ["ORDERS_TABLE"])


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


def list_orders(event, customer_id):
    token = (event.get("queryStringParameters") or {}).get("next_token")
    key = None
    if token:
        try:
            if not isinstance(token, str) or len(token) > 2048:
                raise ValueError("Invalid cursor")
            key = json.loads(base64.b64decode(token, altchars=b"-_", validate=True))
            if (
                not isinstance(key, dict)
                or set(key) != {"order_id", "owner_sub", "created_at"}
                or any(not isinstance(value, str) or not value for value in key.values())
                or key["owner_sub"] != customer_id
            ):
                raise ValueError("Invalid cursor")
        except (ValueError, UnicodeDecodeError, binascii.Error):
            return response(400, {"error": "Invalid pagination token"})

    args = {
        "IndexName": "orders-by-owner",
        "KeyConditionExpression": "#owner = :owner",
        "ExpressionAttributeNames": {
            "#owner": "owner_sub",
            "#id": "order_id",
            "#created": "created_at",
            "#status": "status",
            "#items": "items",
            "#failure": "failure_step",
        },
        "ExpressionAttributeValues": {":owner": customer_id},
        "ProjectionExpression": "#id, #created, #status, #items, #failure",
        "ScanIndexForward": False,
        "Limit": 20,
    }
    if key:
        args["ExclusiveStartKey"] = key
    result = table.query(**args)
    last_key = result.get("LastEvaluatedKey")
    next_token = base64.urlsafe_b64encode(json.dumps(last_key).encode()).decode() if last_key else None
    return response(200, {"orders": result["Items"], "next_token": next_token})


def handler(event, context):
    claims = (((event.get("requestContext") or {}).get("authorizer") or {}).get("jwt") or {}).get("claims") or {}
    customer_id = claims.get("sub")
    if not isinstance(customer_id, str) or not customer_id:
        return response(401, {"error": "Authentication required"})

    if event.get("routeKey") == "GET /orders":
        return list_orders(event, customer_id)

    order_id = (event.get("pathParameters") or {}).get("order_id")
    if not order_id:
        return response(400, {"error": "order_id is required"})

    item = table.get_item(Key={"order_id": order_id}).get("Item")
    if not item or item.get("owner_sub") != customer_id:
        return response(404, {"error": "Order not found"})

    return response(200, item)
