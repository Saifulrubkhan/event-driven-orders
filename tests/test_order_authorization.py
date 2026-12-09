import importlib.util
import json
import os
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]


class FakeTable:
    def __init__(self):
        self.items = {}

    def put_item(self, Item):
        self.items[Item["order_id"]] = Item

    def get_item(self, Key, **kwargs):
        item = self.items.get(Key["order_id"])
        if not item:
            return {}
        fields = set(kwargs["ExpressionAttributeNames"].values())
        return {"Item": {k: v for k, v in item.items() if k in fields}}


def load_handler(path, table):
    boto3 = types.ModuleType("boto3")
    boto3.resource = lambda service: types.SimpleNamespace(Table=lambda name: table)
    spec = importlib.util.spec_from_file_location(path.parent.name, path)
    module = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, {"boto3": boto3}), patch.dict(os.environ, {"ORDERS_TABLE": "test"}):
        spec.loader.exec_module(module)
    return module


def event(sub=None, body=None, order_id=None):
    return {
        "routeKey": "GET /orders/{order_id}" if order_id else "POST /orders",
        "requestContext": {"authorizer": {"jwt": {"claims": {"sub": sub}}}},
        "body": json.dumps(body),
        "pathParameters": {"order_id": order_id},
    }


class OrderAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.table = FakeTable()
        self.orders = load_handler(ROOT / "src/orders/handler.py", self.table)
        self.body = {"customer_id": "forged", "items": [{"sku": "book", "quantity": 1}]}

    def test_missing_identity_is_rejected(self):
        self.assertEqual(self.orders.handler(event(body=self.body), None)["statusCode"], 401)
        self.assertEqual(self.orders.handler(event(order_id="id"), None)["statusCode"], 401)
        self.assertEqual(self.table.items, {})

    def test_owner_is_from_claim_and_other_user_cannot_read(self):
        created = self.orders.handler(event("alice", self.body), None)
        order_id = json.loads(created["body"])["order_id"]
        self.assertEqual(created["statusCode"], 202)
        self.assertEqual(self.table.items[order_id]["owner_sub"], "alice")
        self.assertEqual(self.table.items[order_id]["simulate_failure"], "none")
        fetched = self.orders.handler(event("alice", order_id=order_id), None)
        self.assertEqual(fetched["statusCode"], 200)
        body = json.loads(fetched["body"])
        self.assertEqual(set(body), {"order_id", "created_at", "status", "items"})
        self.assertNotIn("simulate_failure", body)
        self.assertEqual(self.orders.handler(event("bob", order_id=order_id), None)["statusCode"], 404)

    def test_old_orders_are_denied_even_if_customer_id_matches(self):
        self.table.items["old"] = {"order_id": "old", "customer_id": "alice"}
        self.assertEqual(self.orders.handler(event("alice", order_id="old"), None)["statusCode"], 404)

    def test_failure_sku_is_stored_for_the_workflow(self):
        for sku, step in [("FAIL-RESERVE", "reserve"), ("FAIL-PAYMENT", "payment"), ("FAIL-SHIP", "shipping")]:
            created = self.orders.handler(event("alice", {"items": [{"sku": sku, "quantity": 1}]}), None)
            order_id = json.loads(created["body"])["order_id"]
            self.assertEqual(self.table.items[order_id]["simulate_failure"], step)

    def test_repeated_requests_create_separate_orders(self):
        first = self.orders.handler(event("alice", self.body), None)
        second = self.orders.handler(event("alice", self.body), None)
        self.assertEqual(first["statusCode"], 202)
        self.assertEqual(second["statusCode"], 202)
        self.assertNotEqual(json.loads(first["body"])["order_id"], json.loads(second["body"])["order_id"])
        self.assertEqual(len(self.table.items), 2)


if __name__ == "__main__":
    unittest.main()
