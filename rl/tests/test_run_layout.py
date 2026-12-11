import json

import pytest
from checkpoint_fixtures import certified

from samstone_rl.models.policy import build_policy
from samstone_rl.utils.certification import require_certified
from samstone_rl.utils.checkpoints import file_checksum, load_checkpoint, save_checkpoint
from samstone_rl.utils.run_layout import artifact_path, canonical_config


def test_legacy_checkpoint_keeps_its_signature_while_names_are_resolved(tmp_path):
    config = {"model": {"hidden_dim": 8}, "output_dir": "runs/ppo_phase4_aligned_v3"}
    checkpoint = certified(
        {"config": config, "model": build_policy(config).state_dict()}, "foundation"
    )
    certificate = checkpoint["certification"]
    certificate["phase"] = "phase4"
    checkpoint["phase4_automation"] = {"status": "completed"}
    path = tmp_path / "phase4_validated.pt"
    save_checkpoint(path, checkpoint)
    digest = file_checksum(path)

    loaded = load_checkpoint(artifact_path(tmp_path, "foundation_validated.pt"))
    assert loaded["config"]["output_dir"] == "runs/01_socle_universel"
    assert loaded["foundation_automation"]["status"] == "completed"
    assert loaded["certification"] == certificate
    require_certified(loaded, "foundation", loaded["provenance"])
    with pytest.raises(ValueError, match="certification specialization"):
        require_certified(loaded, "specialization", loaded["provenance"])
    assert file_checksum(path) == digest


def test_legacy_config_matches_layout_without_changing_training_values(tmp_path):
    old = {
        "output_dir": "runs/boss_specialists",
        "specialization": {
            "output_root": "runs/boss_specialists",
            "ladder": {"output_root": "runs/boss_specialists_pilote", "maximum_updates": 1600},
        },
        "ppo": {"learning_rate": 0.00005},
    }
    new = canonical_config(old)
    assert old["specialization"]["ladder"]["output_root"] == "runs/boss_specialists_pilote"
    assert new["specialization"]["ladder"]["output_root"] == "runs/04_specialisation_boss/pilote"
    assert canonical_config(new) == new and new["ppo"] == old["ppo"]

    report = tmp_path / "phase6_gate_veskar.json"
    report.write_text(json.dumps({"god_id": "veskar"}), encoding="utf-8")
    assert artifact_path(tmp_path, "deck_search_gate_veskar.json") == report
