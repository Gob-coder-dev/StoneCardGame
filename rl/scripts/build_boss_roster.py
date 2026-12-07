#!/usr/bin/env python3
from __future__ import annotations

import argparse
from pathlib import Path

from samstone_rl.specialization import build_boss_roster


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Fige les six meilleurs decks valides de recherche de decks."
    )
    parser.add_argument("reports", type=Path, help="dossier des deck_search_gate_<dieu>.json")
    parser.add_argument("self_play_checkpoint", type=Path)
    parser.add_argument(
        "--pilot", action="store_true", help="retenir les meilleurs finalistes du pilote"
    )
    parser.add_argument(
        "--reuse", action="store_true", help="reprendre le meme registre sans le modifier"
    )
    parser.add_argument(
        "--output", type=Path, default=Path("runs/04_specialisation_boss/officiel/boss_roster.json")
    )
    args = parser.parse_args()
    roster = build_boss_roster(
        args.reports, args.self_play_checkpoint, args.output, pilot=args.pilot, reuse=args.reuse
    )
    print(f"Registre cree: {args.output.resolve()} ({len(roster.decks)} boss)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
