#!/usr/bin/env python3
"""Install the six local boss policies tested in the comparison tournament."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory

from samstone_rl.models.export import export_policy
from samstone_rl.specialization.roster import BOSS_GODS
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint
from samstone_rl.utils.provenance import provenance


def main() -> None:
    rl = Path(__file__).resolve().parents[1]
    pilot = rl / "runs/04_specialisation_boss/comparaison"
    report = json.loads((rl / "runs/comparaison_boss/rapport.json").read_text(encoding="utf-8"))
    selected = report["protocol"]["checkpoints"]
    if report["perspective"] != "specialists" or set(selected) != set(BOSS_GODS):
        raise ValueError("Le rapport doit contenir les six spécialistes du tournoi.")
    output = rl.parent / "game/data/bosses"
    current = provenance()
    checkpoints = {}
    for god in BOSS_GODS:
        entry = selected[god]
        checkpoint = pilot / god / "palier_2.pt"
        if (
            entry["status"] != "completed"
            or entry["checkpoint"] != checkpoint.name
            or entry["sha256"] != file_checksum(checkpoint)
        ):
            raise ValueError(f"{god}: checkpoint différent de celui du tournoi.")
        payload = load_checkpoint(checkpoint)
        if payload["specialization"]["god_id"] != god or any(
            payload["provenance"][key] != current[key] for key in ("content", "game_rules")
        ):
            raise ValueError(f"{god}: checkpoint incompatible avec le jeu actuel.")
        checkpoints[god] = checkpoint

    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as temp:
        staging = Path(temp)
        for god, checkpoint in checkpoints.items():
            export_policy(checkpoint, staging / f"{god}.sspolicy", allow_unvalidated=True)
        for god in checkpoints:
            target = output / f"{god}.sspolicy"
            (staging / target.name).replace(target)
            print(f"{god}: {target.stat().st_size:,} octets")


if __name__ == "__main__":
    main()
