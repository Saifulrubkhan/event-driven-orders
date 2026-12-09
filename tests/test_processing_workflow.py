import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def simulate_flow(failure_step):
    template = (ROOT / "terraform/order-workflow.asl.json.tftpl").read_text()
    workflow = json.loads(template.replace("${table_name}", "orders"))
    states = workflow["States"]
    current = "CheckReservation"
    visited = []
    while True:
        visited.append(current)
        state = states[current]
        if state.get("End"):
            return visited
        if state["Type"] == "Choice":
            matching = next(
                (choice for choice in state["Choices"] if choice.get("StringEquals") == failure_step),
                None,
            )
            current = matching["Next"] if matching else state["Default"]
        else:
            current = state["Next"]


class ProcessingWorkflowTests(unittest.TestCase):
    def test_create_event_reaches_completed_or_failed(self):
        self.assertEqual(
            simulate_flow("none"),
            ["CheckReservation", "SimulateReservation", "CheckPayment", "SimulatePayment",
             "CheckShipping", "SimulateShipping", "MarkCompleted"],
        )
        self.assertEqual(simulate_flow("reserve"), ["CheckReservation", "MarkFailed"])
        self.assertEqual(simulate_flow("payment")[-1], "MarkFailed")
        self.assertEqual(simulate_flow("shipping")[-1], "MarkFailed")


if __name__ == "__main__":
    unittest.main()
