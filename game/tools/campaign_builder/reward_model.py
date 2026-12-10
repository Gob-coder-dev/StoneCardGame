"""Calcule les récompenses affichées et versées pour chaque rencontre."""
from __future__ import annotations

from typing import Any


def assign_rewards(nodes: dict[str, dict[str, Any]], config: dict[str, Any],
                   starter_lineages: list[str]) -> None:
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
        node["rewards"] = {
            "neutral_souls": round(neutral * factor),
            "divine_souls": round(divine * factor),
            "card_rewards": [{"lineage_id": lineage} for lineage in starter_lineages]
            if node_id == "tuto_01" else [],
        }
