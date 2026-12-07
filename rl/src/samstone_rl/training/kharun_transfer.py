"""Verify evaluated phase-5 weights before transferring them across rules or catalogues."""

import json
from pathlib import Path

from samstone_rl.fast_engine.catalog import StoneCatalog
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint, state_checksum
from samstone_rl.utils.provenance import provenance


def _verified_candidate(report_path: Path):
    report_path = report_path.resolve()
    if not report_path.name.endswith(".report.json") or report_path.parent.name != "candidates":
        raise ValueError("utiliser un rapport de candidat de phase 5")
    candidate = report_path.with_name(report_path.name.removesuffix(".report.json") + ".pt")
    reference = report_path.parents[3] / "phase4_baseline.pt"
    report = json.loads(report_path.read_text(encoding="utf-8"))
    source = load_checkpoint(candidate)
    if (
        report.get("protocol") != "champion_v1"
        or report.get("candidate_sha256") != file_checksum(candidate)
        or report.get("candidate_policy") != state_checksum(source["model"])
        or report.get("phase4_reference_sha256") != file_checksum(reference)
        or report.get("provenance") != source.get("provenance")
        or not report.get("guards", {}).get("passed")
        or not report.get("confirmations")
    ):
        raise ValueError("rapport ou checkpoint source de phase 5 incompatible")
    transfer = dict(
        source=str(candidate),
        sha256=report["candidate_sha256"],
        promotion_report=str(report_path),
        promotion_report_sha256=file_checksum(report_path),
        transfer_rules=True,
    )
    return reference, source, transfer


def load_kharun_transfer(report_path: Path, previous_family: Path):
    reference, source, transfer = _verified_candidate(report_path)

    current_catalog = StoneCatalog()
    current = provenance(current_catalog)
    previous = StoneCatalog(
        family_overrides={"kharun": json.loads(previous_family.read_text(encoding="utf-8-sig"))},
        legacy_identity=True,
    )
    recorded = source["provenance"]
    if (
        previous.checksum != recorded["content"]
        or previous.checksum == current["content"]
        or any(current[key] != recorded[key] for key in ("schema", "game_rules", "feature_schema"))
        or previous.definitions.keys() != current_catalog.definitions.keys()
    ):
        raise ValueError("la migration exige les memes regles et uniquement la refonte Kharun")
    for stone_id, old in previous.definitions.items():
        new = current_catalog.definition(stone_id)
        mutable = {"blades", "shields"} if old["affinity"] == "kharun" else set()
        if old.keys() - mutable != new.keys() - mutable or any(
            old[key] != new[key] for key in old.keys() - mutable
        ):
            raise ValueError(f"modification hors refonte Kharun: {stone_id}")

    transfer["previous_content"] = previous.checksum
    return reference, source, transfer


def load_balance_transfer(report_path: Path):
    """Reconstruct the predecessor catalogue and import only the verified weights."""
    reference, source, transfer = _verified_candidate(report_path)
    latest = StoneCatalog()
    path = latest.game_root / "data/monsters/nerava.json"
    previous_family = json.loads(path.read_text(encoding="utf-8-sig"))
    for lineage in previous_family["lineages"]:
        lineage["effects"] = [
            "weaken_on_failed_attack" if effect in ("weaken_row", "weaken_column") else effect
            for effect in lineage.get("effects", ())
        ]
    previous = StoneCatalog(family_overrides={"nerava": previous_family}, legacy_identity=True)
    current = provenance(latest)
    recorded = source["provenance"]
    if previous.checksum != recorded["content"] or any(
        current[key] != recorded[key] for key in ("schema", "feature_schema")
    ):
        raise ValueError("le checkpoint ne correspond pas au catalogue avant reequilibrage")
    transfer.update(
        previous_content=load_checkpoint(reference)["provenance"]["content"],
        source_content=previous.checksum,
        migration="god_balance",
    )
    return reference, source, transfer


def load_swarm_transfer(report_path: Path):
    """Import evaluated weights across the Swarm rule change, with no league or optimizer."""
    reference, source, transfer = _verified_candidate(report_path)
    current, recorded = provenance(), source["provenance"]
    if current["game_rules"] == recorded.get("game_rules") or any(
        current[key] != recorded.get(key) for key in ("schema", "content", "feature_schema")
    ):
        raise ValueError("le transfert Essaim exige de nouvelles regles et le meme catalogue")
    transfer.update(
        previous_content=load_checkpoint(reference)["provenance"]["content"],
        migration="swarm_fixed_faces",
    )
    return reference, source, transfer


def load_catalogue_transfer(report_path: Path):
    """Import evaluated weights after a catalogue change with the same model inputs."""
    reference, source, transfer = _verified_candidate(report_path)
    current, recorded = provenance(), source["provenance"]
    if current["content"] == recorded.get("content") or any(
        current[key] != recorded.get(key) for key in ("schema", "feature_schema")
    ):
        raise ValueError("le transfert de catalogue exige un nouveau contenu et les memes entrees")
    transfer.update(
        previous_content=load_checkpoint(reference)["provenance"]["content"],
        source_content=recorded["content"],
        migration="catalogue",
    )
    return reference, source, transfer


def load_adaptation_source(source_path: Path):
    """Use a trained phase-5 learner as the starting policy for a new pilot run."""
    source_path = source_path.resolve()
    source = load_checkpoint(source_path)
    phase5 = source.get("phase5", {})
    if not phase5.get("champion_curriculum") or source.get("update", 0) <= 0:
        raise ValueError("l'adaptation exige un checkpoint entraine de phase 5")

    reference = source_path.with_name("phase4_baseline.pt")
    if not reference.is_file() or file_checksum(reference) != phase5.get("initial_policy_checksum"):
        raise ValueError("reference phase 4 du run source absente ou alteree")

    current, recorded = provenance(), source.get("provenance", {})
    if any(current[key] != recorded.get(key) for key in ("schema", "feature_schema")):
        raise ValueError("les entrees du modele source sont incompatibles avec l'adaptation")

    return reference, source, dict(
        source=str(source_path),
        sha256=file_checksum(source_path),
        transfer_rules=True,
        previous_content=load_checkpoint(reference)["provenance"]["content"],
        source_content=recorded.get("content"),
        migration="phase5_adaptation",
    )
