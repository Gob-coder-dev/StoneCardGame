#!/usr/bin/env python3
"""Export the six local review policies from the completed pilot."""
from pathlib import Path

from samstone_rl.models.export import export_policy
from samstone_rl.specialization.roster import BOSS_GODS


def main() -> None:
    rl = Path(__file__).resolve().parents[1]
    pilot = rl / "runs/04_specialisation_boss/pilote"
    output = rl.parent / "game/data/bosses"
    checkpoints = {god: pilot / god / "palier_2.pt" for god in BOSS_GODS}
    for checkpoint in checkpoints.values():
        if not checkpoint.is_file():
            raise FileNotFoundError(checkpoint)
    for god, checkpoint in checkpoints.items():
        target = output / f"{god}.sspolicy"
        export_policy(checkpoint, target, allow_unvalidated=True)
        print(f"{god}: {target.stat().st_size:,} octets")


if __name__ == "__main__":
    main()
