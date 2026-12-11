"""Shared persistence retains the Windows reader-lock fix after experiment cleanup."""

from pathlib import Path

import numpy as np
import pytest
import torch

from samstone_rl.utils import checkpoints


def test_data_checkpoint_round_trips_without_pytorch_deserialization(tmp_path, monkeypatch):
    path = tmp_path / "model.pt"
    state = torch.nn.Linear(2, 1).state_dict()
    payload = {
        "model": state,
        "optimizer": {"state": {0: {"step": torch.tensor(5)}}},
        "rng": {"extra": (np.array([2, 4], dtype=np.uint32), torch.get_rng_state())},
        "empty": torch.empty(0, 2, dtype=torch.bfloat16),
    }

    def unexpected_load(*args, **kwargs):
        pytest.fail("the data-only reader called torch.load")

    monkeypatch.setattr(torch, "load", unexpected_load)
    checkpoints.save_checkpoint(path, payload)
    restored = checkpoints.load_checkpoint(path)
    for name in state:
        torch.testing.assert_close(restored["model"][name], state[name])
    assert restored["model"]._metadata == state._metadata
    assert restored["optimizer"]["state"][0]["step"].item() == 5
    assert isinstance(restored["rng"]["extra"], tuple)
    np.testing.assert_array_equal(restored["rng"]["extra"][0], payload["rng"]["extra"][0])
    assert torch.equal(restored["rng"]["extra"][1], payload["rng"]["extra"][1])
    torch.testing.assert_close(restored["empty"], payload["empty"])


def test_legacy_checkpoint_is_blocked_on_affected_pytorch(tmp_path, monkeypatch):
    path = tmp_path / "legacy.pt"
    torch.save({"model": {}}, path)

    def unexpected_load(*args, **kwargs):
        pytest.fail("the legacy file reached the affected torch.load")

    monkeypatch.setattr(torch, "__version__", "2.9.1")
    monkeypatch.setattr(torch, "load", unexpected_load)
    with pytest.raises(ValueError, match="convert_checkpoint.py"):
        checkpoints.load_checkpoint(path)


def test_legacy_checkpoint_uses_restricted_loader_on_patched_pytorch(tmp_path, monkeypatch):
    path = tmp_path / "legacy.pt"
    torch.save({"model": {}}, path)

    def restricted_load(stream, *, map_location, weights_only):
        assert stream.tell() == 0
        assert map_location == "cpu"
        assert weights_only is True
        return {"model": {}}

    monkeypatch.setattr(torch, "__version__", "2.10.0+cpu")
    monkeypatch.setattr(torch, "load", restricted_load)
    assert checkpoints.load_checkpoint(path) == {"model": {}}


def test_atomic_text_retries_windows_lock_without_exposing_partial_data(tmp_path, monkeypatch):
    path = tmp_path / "manifest.json"
    checkpoints.atomic_text(path, "old")
    replace = Path.replace
    attempts = 0
    sleeps = []

    def retry(temporary, target):
        nonlocal attempts
        attempts += 1
        assert path.read_text() == "old"
        if attempts < 3:
            error = PermissionError("Windows reader")
            error.winerror = 5
            raise error
        return replace(temporary, target)

    monkeypatch.setattr(Path, "replace", retry)
    monkeypatch.setattr(checkpoints.time, "sleep", sleeps.append)
    checkpoints.atomic_text(path, "new")
    assert path.read_text() == "new" and attempts == 3 and len(sleeps) == 2
    assert not list(tmp_path.glob("*.tmp"))


def test_persistent_lock_is_bounded_and_previous_file_preserved(tmp_path, monkeypatch):
    path = tmp_path / "manifest.json"
    checkpoints.atomic_text(path, "old")
    sleeps = []

    def locked(*args):
        error = PermissionError("Windows reader")
        error.winerror = 32
        raise error

    monkeypatch.setattr(Path, "replace", locked)
    monkeypatch.setattr(checkpoints.time, "sleep", sleeps.append)
    with pytest.raises(PermissionError):
        checkpoints.atomic_text(path, "new")
    assert path.read_text() == "old" and len(sleeps) == 40 and sum(sleeps) < 4
    assert not list(tmp_path.glob("*.tmp"))
