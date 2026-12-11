"""Verified checkpoint I/O with an interrupted-write recovery journal.

The journal is committed before replacing the model and removed after the
sidecar. A loader repairs only an interrupted transaction whose exact bytes
match its journal; unrelated corruption is always rejected.
"""

from __future__ import annotations

import hashlib
import json
import os
import tempfile
import time
from pathlib import Path
from typing import Any, BinaryIO

import torch
from packaging.version import Version

from . import checkpoint_format
from .run_layout import canonical_checkpoint


def file_checksum(path: str | Path) -> str:
    with Path(path).open("rb") as stream:
        return _stream_checksum(stream)


def _stream_checksum(stream: BinaryIO) -> str:
    digest = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(block)
    return digest.hexdigest()


def policy_checksum(model: torch.nn.Module) -> str:
    """Stable weight identity, independent of torch.save archive metadata."""
    return state_checksum(model.state_dict())


def state_checksum(state: dict[str, torch.Tensor]) -> str:
    digest = hashlib.sha256()
    for name, tensor in sorted(state.items()):
        value = tensor.detach().cpu().contiguous()
        digest.update(f"{name}:{value.dtype}:{tuple(value.shape)}:".encode())
        digest.update(value.numpy().tobytes())
    return digest.hexdigest()


def replace_with_retry(temporary: Path, target: Path) -> None:
    """Keep replacement atomic while a Windows reader briefly denies delete."""
    for attempt in range(41):
        try:
            temporary.replace(target)
            return
        except PermissionError as error:
            if getattr(error, "winerror", None) not in (5, 32, 33) or attempt == 40:
                raise
            time.sleep(min(0.01 * 2**attempt, 0.1))


def atomic_text(path: Path, text: str) -> None:
    with tempfile.NamedTemporaryFile(
        mode="w",
        encoding="utf-8",
        newline="\n",
        dir=path.parent,
        prefix=path.name + ".",
        suffix=".tmp",
        delete=False,
    ) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(text)
            stream.flush()
            os.fsync(stream.fileno())
        except BaseException:
            stream.close()
            temporary.unlink(missing_ok=True)
            raise
    try:
        replace_with_retry(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def save_checkpoint(path: str | Path, payload: dict[str, Any]) -> None:
    target = Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    temporary = target.with_suffix(target.suffix + ".tmp")
    try:
        with temporary.open("wb") as stream:
            checkpoint_format.write_checkpoint(stream, payload)
            stream.flush()
            os.fsync(stream.fileno())
    except Exception:
        temporary.unlink(missing_ok=True)
        raise
    checksum = file_checksum(temporary)
    journal = target.with_suffix(target.suffix + ".pending.json")
    atomic_text(journal, json.dumps({"target": target.name, "sha256": checksum}))
    replace_with_retry(temporary, target)
    atomic_text(target.with_suffix(target.suffix + ".sha256"), f"{checksum}  {target.name}\n")
    journal.unlink()


def load_checkpoint(path: str | Path) -> dict[str, Any]:
    target = Path(path).resolve()
    sidecar = target.with_suffix(target.suffix + ".sha256")
    journal = target.with_suffix(target.suffix + ".pending.json")
    with target.open("rb") as stream:
        actual = _stream_checksum(stream)
        if journal.is_file():
            pending = json.loads(journal.read_text(encoding="utf-8"))
            if pending.get("target") == target.name and pending.get("sha256") == actual:
                atomic_text(sidecar, f"{actual}  {target.name}\n")
                journal.unlink()
        if sidecar.is_file():
            fields = sidecar.read_text(encoding="ascii").split()
            if not fields or fields[0] != actual:
                raise ValueError(f"checksum invalide pour {target}")
        stream.seek(0)
        payload = checkpoint_format.read_checkpoint(stream)
        if payload is None:
            # Versions <= 2.9.1: GHSA-63cw-57p8-fm3p affects even weights_only.
            if Version(str(torch.__version__)) < Version("2.10.0"):
                raise ValueError(
                    f"checkpoint PyTorch ancien : {target}. Utilisez scripts/convert_checkpoint.py "
                    "dans un environnement CPU avec PyTorch 2.10 ou plus récent."
                )
            stream.seek(0)
            payload = torch.load(stream, map_location="cpu", weights_only=True)
        return canonical_checkpoint(payload)
