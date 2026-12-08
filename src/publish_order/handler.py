import json
import os

import boto3


events = boto3.client("events")
event_bus = os.environ["EVENT_BUS"]
failures = {
    "FAIL-RESERVE": "reserve",
    "FAIL-PAYMENT": "payment",
    "FAIL-SHIP": "shipping",
}


def handler(event, context):
    entries = []
    for record in event["Records"]:
        if record["eventName"] != "INSERT":
            continue
        image = record["dynamodb"]["NewImage"]
        order_id = image["order_id"]["S"]
        skus = {item["M"]["sku"]["S"] for item in image["items"]["L"]}
        failure = next((stage for sku, stage in failures.items() if sku in skus), "none")
        entries.append({
            "Source": "orders",
            "DetailType": "OrderPlaced",
            "Detail": json.dumps({"order_id": order_id, "failure_step": failure}),
            "EventBusName": event_bus,
        })

    if entries:
        result = events.put_events(Entries=entries)
        if result["FailedEntryCount"]:
            errors = [entry.get("ErrorCode", "Unknown") for entry in result["Entries"] if "ErrorCode" in entry]
            raise RuntimeError(f"EventBridge failed to publish order events: {errors}")
