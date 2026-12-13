#!/usr/bin/env python3
"""The Grok connector's read and write rules, with no phone and no tunnel."""

from __future__ import annotations

import unittest

import grok_bridge


def bridge_with_snapshot():
    bridge = grok_bridge.Bridge()
    bridge.token = "phone-token"
    bridge.snapshot = {
        "steps": 4200,
        "stepGoal": 8000,
        "stepVerdict": "notDone",
        "mealGoals": dict(grok_bridge.MEAL_DEFAULTS),
        "alarm": {"enabled": False, "hour": 7, "minute": 0},
        "routines": [],
        "workouts": [{"sport": "Windsurfing", "kcal": 500}],
    }
    return bridge


class GrokBridgeTests(unittest.TestCase):
    def test_read_returns_the_phone_snapshot(self):
        bridge = bridge_with_snapshot()
        result = bridge.call_tool("read_fitness", {})
        self.assertFalse(result["isError"])
        self.assertIn("Windsurfing", result["content"][0]["text"])
        self.assertIn("4200", result["content"][0]["text"])

    def test_step_meal_alarm_and_routines_queue_for_the_phone(self):
        bridge = bridge_with_snapshot()
        bridge.call_tool("set_step_goal", {"goal": 50})
        bridge.call_tool("set_meal_goals", {"kcal": 2400, "protein": 180})
        bridge.call_tool("set_wake_alarm", {"enabled": True, "hour": 6, "minute": 15})
        bridge.call_tool("set_gym_routines", {"routines": [
            {"name": " Push ", "exercises": [" Bench press ", ""]},
        ]})
        self.assertEqual(bridge.snapshot["stepGoal"], 1000)
        self.assertEqual(bridge.snapshot["stepVerdict"], "done")
        self.assertEqual(bridge.snapshot["mealGoals"]["kcal"], 2400)
        self.assertEqual(bridge.snapshot["mealGoals"]["protein"], 180)
        self.assertEqual(bridge.snapshot["mealGoals"]["carbs"], 220)
        self.assertEqual(bridge.snapshot["alarm"], {"enabled": True, "hour": 6, "minute": 15})
        self.assertEqual(bridge.snapshot["routines"], [{"name": "Push", "exercises": ["Bench press"]}])
        self.assertEqual([w["name"] for w in bridge.writes], [
            "set_step_goal", "set_meal_goals", "set_wake_alarm", "set_gym_routines"])

    def test_a_day_routine_leaves_the_other_days(self):
        bridge = bridge_with_snapshot()
        bridge.snapshot["routines"] = [
            {"name": "Push", "exercises": ["Bench press"], "day": "2026-12-11"},
        ]
        bridge.call_tool("set_gym_routines", {"routines": [
            {"name": "Pull", "exercises": [" Row "], "day": "2026-12-12"},
            {"name": "Anytime", "exercises": ["Walk"], "day": "Monday"},
        ]})
        self.assertEqual(bridge.snapshot["routines"], [
            {"name": "Push", "exercises": ["Bench press"], "day": "2026-12-11"},
            {"name": "Pull", "exercises": ["Row"], "day": "2026-12-12"},
            {"name": "Anytime", "exercises": ["Walk"]},
        ])

    def test_a_behind_phone_does_not_erase_a_write(self):
        bridge = bridge_with_snapshot()
        bridge.call_tool("set_step_goal", {"goal": 12000})
        status, payload = bridge.sync("phone-token", 0, {"steps": 4200, "stepGoal": 8000})
        self.assertEqual(status, 200)
        self.assertEqual(payload["writes"][0]["goal"], 12000)
        self.assertEqual(bridge.snapshot["stepGoal"], 12000)
        status, payload = bridge.sync("phone-token", 1, {"steps": 4200, "stepGoal": 12000, "workouts": []})
        self.assertEqual(payload["writes"], [])
        self.assertEqual(bridge.snapshot["stepGoal"], 12000)
        self.assertEqual(bridge.snapshot["workouts"], [])

    def test_mcp_rejects_a_missing_token(self):
        bridge = bridge_with_snapshot()
        status, payload = grok_bridge.handle_rpc(
            bridge, {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}, False)
        self.assertEqual(status, 401)
        self.assertEqual(payload["error"]["code"], -32001)

    def test_initialize_and_tools_list(self):
        bridge = bridge_with_snapshot()
        status, payload = grok_bridge.handle_rpc(bridge, {
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": {"protocolVersion": "2025-03-26"},
        }, True)
        self.assertEqual(status, 200)
        self.assertEqual(payload["result"]["serverInfo"]["name"], "NOOP")
        status, payload = grok_bridge.handle_rpc(
            bridge, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}, True)
        names = [tool["name"] for tool in payload["result"]["tools"]]
        self.assertEqual(names, [
            "read_fitness", "set_step_goal", "set_meal_goals", "set_wake_alarm", "set_gym_routines"])


if __name__ == "__main__":
    unittest.main()
