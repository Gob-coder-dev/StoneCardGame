#!/usr/bin/env python3
"""Freeze the deck-search profile with both sets of reference opponents."""

import argparse
import json
from pathlib import Path

import yaml

from samstone_rl.utils.checkpoints import atomic_text
from samstone_rl.utils.run_layout import artifact_path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("reports", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.is_file():
        return
    config = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    for reference in list(config["opponents"]):
        god = reference["god"]
        report = json.loads(
            artifact_path(args.reports, f"deck_search_gate_{god}.json").read_bytes()
        )
        if report["god_id"] != god or not report["finalists"]:
            raise ValueError(f"rapport de finaliste incompatible pour {god}")
        config["opponents"].append(
            {"id": f"finaliste_{god}", "god": god, "deck": report["finalists"][0]["stone_ids"]}
        )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    atomic_text(args.output, yaml.safe_dump(config, sort_keys=False))


if __name__ == "__main__":
    main()
