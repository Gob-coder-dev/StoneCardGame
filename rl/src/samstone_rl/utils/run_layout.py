"""Compatibility boundary for artifacts from the numbered training pipeline."""

from pathlib import Path

CHECKPOINT_SCHEMA = 3

_LEGACY_KEYS = {"phase4_automation": "foundation_automation", "phase5": "self_play"}
_LEGACY_STAGES = {"phase4": "foundation", "phase5": "self_play", "boss": "specialization"}
_LEGACY_FILES = {
    "foundation_baseline.pt": "phase4_baseline.pt",
    "foundation_validated.pt": "phase4_validated.pt",
    "foundation_status.json": "phase4_status.json",
    "self_play_validated.pt": "phase5_validated.pt",
    "self_play_status.json": "phase5_status.json",
    "specialization_status.json": "phase6b_status.json",
    "evaluations/foundation": "evaluations/phase4",
    "evaluations/self_play": "evaluations/phase5",
}
_LEGACY_OUTPUTS = {
    "runs/ppo_phase4_aligned_v3": "runs/01_socle_universel",
    "runs/ppo_phase4_rebalanced": "runs/01_socle_universel_tactique",
    "runs/ppo_self_play_v2": "runs/02_self_play",
    "runs/deck_evolution": "runs/03_recherche_decks/officielle",
    "runs/deck_evolution_god_balance": "runs/03_recherche_decks/officielle",
    "runs/boss_specialists": "runs/04_specialisation_boss/officiel",
    "runs/boss_specialists_pilote": "runs/04_specialisation_boss/pilote",
}

# Source tree of the active specialist campaign before the layout-only migration.
_PREVIOUS_SOURCE = "a906b807db5e7c508a64810a6d597686906688b350714591a263e044b8747f77"


def canonical_stage(name):
    return _LEGACY_STAGES.get(name, name)


def artifact_paths(root: Path, name: str) -> tuple[Path, ...]:
    target = root / name
    legacy = _LEGACY_FILES.get(name)
    if name.startswith("deck_search_"):
        legacy = "phase6_" + name.removeprefix("deck_search_")
    for new_directory in ("evaluations/foundation", "evaluations/self_play"):
        if name.startswith(f"{new_directory}/"):
            legacy = _LEGACY_FILES[new_directory] + name[len(new_directory) :]
    return (target,) if legacy is None else (target, root / legacy)


def artifact_path(root: Path, name: str) -> Path:
    paths = artifact_paths(root, name)
    return next((path for path in paths if path.exists()), paths[0])


def reference_checksum(report: dict):
    return report.get("foundation_reference_sha256", report.get("phase4_reference_sha256"))


def _renamed_keys(record: dict) -> dict:
    result = dict(record)
    for old, new in _LEGACY_KEYS.items():
        if old in result:
            if new in result and result[new] != result[old]:
                raise ValueError(f"les deux cles {old} et {new} se contredisent")
            result[new] = result.pop(old)
    return result


def _canonical_output(value):
    if isinstance(value, str):
        normalized = value.replace("\\", "/").removeprefix("./")
        name = normalized.removesuffix("/league")
        if name in _LEGACY_OUTPUTS:
            return _LEGACY_OUTPUTS[name] + normalized[len(name) :]
    return value


def canonical_config(config: dict) -> dict:
    result = _renamed_keys(config)
    if result.get("self_play", {}).get("activation") in (
        "after_phase4_gate",
        "after_foundation_gate",
    ):
        # This old socle profile block was never consumed by its trainer.
        del result["self_play"]
    if "output_dir" in result:
        result["output_dir"] = _canonical_output(result["output_dir"])
    for key in ("specialization", "self_play"):
        if key in result:
            result[key] = dict(result[key])
            for entry in ("output_root",):
                if entry in result[key]:
                    result[key][entry] = _canonical_output(result[key][entry])
            if "ladder" in result[key]:
                ladder = dict(result[key]["ladder"])
                if "output_root" in ladder:
                    ladder["output_root"] = _canonical_output(ladder["output_root"])
                result[key]["ladder"] = ladder
    return result


def canonical_checkpoint(checkpoint: dict) -> dict:
    result = _renamed_keys(checkpoint)
    if "config" in result:
        result["config"] = canonical_config(result["config"])
    return result


def accepts_layout_migration(checkpoint: dict, current: dict) -> bool:
    saved = checkpoint.get("provenance", {})
    return (
        checkpoint.get("checkpoint_schema") == 2
        and saved.get("python_source") == _PREVIOUS_SOURCE
        and saved.keys() == current.keys()
        and all(saved[key] == value for key, value in current.items() if key != "python_source")
    )
