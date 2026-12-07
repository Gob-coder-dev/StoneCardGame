"""Verify evaluated self-play weights before transferring them across rules or catalogues."""

import json
from pathlib import Path

from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint, state_checksum
from samstone_rl.utils.provenance import provenance
from samstone_rl.utils.run_layout import artifact_path, reference_checksum


def _verified_candidate(report_path: Path):
    report_path = report_path.resolve()
    if not report_path.name.endswith(".report.json") or report_path.parent.name != "candidates":
        raise ValueError("utiliser un rapport de candidat de self-play")
    candidate = report_path.with_name(report_path.name.removesuffix(".report.json") + ".pt")
    reference = artifact_path(report_path.parents[3], "foundation_baseline.pt")
    report = json.loads(report_path.read_text(encoding="utf-8"))
    source = load_checkpoint(candidate)
    if (
        report.get("protocol") != "champion_v1"
        or report.get("candidate_sha256") != file_checksum(candidate)
        or report.get("candidate_policy") != state_checksum(source["model"])
        or reference_checksum(report) != file_checksum(reference)
        or report.get("provenance") != source.get("provenance")
        or not report.get("guards", {}).get("passed")
        or not report.get("confirmations")
    ):
        raise ValueError("rapport ou checkpoint source de self-play incompatible")
    transfer = dict(
        source=str(candidate),
        sha256=report["candidate_sha256"],
        promotion_report=str(report_path),
        promotion_report_sha256=file_checksum(report_path),
        transfer_rules=True,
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
    """Use a trained self-play learner as the starting policy for a new pilot run."""
    source_path = source_path.resolve()
    source = load_checkpoint(source_path)
    self_play = source.get("self_play", {})
    if not self_play.get("champion_curriculum") or source.get("update", 0) <= 0:
        raise ValueError("l'adaptation exige un checkpoint entraine de self-play")

    reference = artifact_path(source_path.parent, "foundation_baseline.pt")
    if not reference.is_file() or file_checksum(reference) != self_play.get(
        "initial_policy_checksum"
    ):
        raise ValueError("reference socle universel du run source absente ou alteree")

    current, recorded = provenance(), source.get("provenance", {})
    if any(current[key] != recorded.get(key) for key in ("schema", "feature_schema")):
        raise ValueError("les entrees du modele source sont incompatibles avec l'adaptation")

    return (
        reference,
        source,
        dict(
            source=str(source_path),
            sha256=file_checksum(source_path),
            transfer_rules=True,
            previous_content=load_checkpoint(reference)["provenance"]["content"],
            source_content=recorded.get("content"),
            migration="self_play_adaptation",
        ),
    )
