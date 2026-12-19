"""Calcule les récompenses affichées et versées pour chaque rencontre."""
from __future__ import annotations

from typing import Any, Container


def assign_rewards(nodes: dict[str, dict[str, Any]], config: dict[str, Any],
                   starter_lineages: list[str], stone_duels: Container[str]) -> None:
    for node_id, node in nodes.items():
        neutral, divine = config["profiles"][node["stage_id"]]
        precision = float(node["encounter"]["ai_profile"]["precision"])
        if node["stage_id"] not in {"tutorial", "initiation"}:
            challenge_bonus = round(precision * 5)
            neutral += challenge_bonus
            divine += challenge_bonus
        factor = float(config.get(f'{node["type"]}_multiplier', 1))
        if node_id == "final_01":
            neutral, divine = config["marathon"]
            factor = 1
        # Stone convertit tout son lot en neutres avant le multiplicateur de famille.
        neutral, divine = round(neutral * factor), round(divine * factor)
        if node_id in stone_duels:
            neutral, divine = neutral + divine, 0
        reward = {
            "neutral_souls": round(neutral * config["neutral_multiplier"]),
            "divine_souls": round(divine * config["divine_multiplier"]),
            "card_rewards": [{"lineage_id": lineage} for lineage in starter_lineages]
            if node_id == "tuto_01" else [],
        }
        if node_id == "final_01":
            first_neutral, first_divine = config["marathon_first_victory"]
            reward["first_victory"] = {"neutral_souls": first_neutral,
                                       "divine_souls": first_divine}
        node["rewards"] = reward
