"""Data-only checkpoint archive shared by the CPU and DirectML environments."""

from __future__ import annotations

import json
from collections import OrderedDict
from typing import Any, BinaryIO
from zipfile import ZipFile, is_zipfile

import numpy as np
import torch

MANIFEST = "samstone-checkpoint-v1.json"
TENSOR_DTYPES = {
    str(dtype).removeprefix("torch."): dtype
    for dtype in (
        torch.bool,
        torch.uint8,
        torch.int8,
        torch.int16,
        torch.int32,
        torch.int64,
        torch.float16,
        torch.bfloat16,
        torch.float32,
        torch.float64,
        torch.complex64,
        torch.complex128,
    )
}


def write_checkpoint(stream: BinaryIO, payload: dict[str, Any]) -> None:
    with ZipFile(stream, "w") as archive:
        array_index = 0

        def encode(value):
            nonlocal array_index
            if value is None or type(value) in (str, bool, int, float):
                return value
            if isinstance(value, np.bool_):
                return bool(value)
            if isinstance(value, np.integer):
                return int(value)
            if isinstance(value, np.floating):
                return float(value)
            if isinstance(value, dict):
                items = [[encode(key), encode(item)] for key, item in value.items()]
                if isinstance(value, OrderedDict):
                    return ["ordered", [items, encode(getattr(value, "_metadata", None))]]
                return ["dict", items]
            if isinstance(value, (list, tuple)):
                return ["tuple" if isinstance(value, tuple) else "list", [encode(v) for v in value]]
            if isinstance(value, torch.Tensor):
                kind, dtype = "tensor", str(value.dtype).removeprefix("torch.")
                if dtype not in TENSOR_DTYPES or value.layout != torch.strided:
                    raise TypeError(f"tenseur de checkpoint non pris en charge : {value.dtype}")
                array = value.detach().cpu().contiguous().reshape(-1).view(torch.uint8).numpy()
            elif isinstance(value, np.ndarray) and value.dtype.kind in "biufc":
                array = np.ascontiguousarray(value)
                kind, dtype = "array", value.dtype.str
            else:
                raise TypeError(f"type de donnée de checkpoint non pris en charge : {type(value)}")
            entry = f"arrays/{array_index}"
            array_index += 1
            with archive.open(entry, "w") as target:
                target.write(memoryview(array).cast("B") if array.size else b"")
            return [kind, [entry, dtype, list(value.shape)]]

        archive.writestr(MANIFEST, json.dumps(encode(payload), separators=(",", ":")))


def read_checkpoint(stream: BinaryIO) -> dict[str, Any] | None:
    archived = is_zipfile(stream)
    stream.seek(0)
    if not archived:
        return None
    with ZipFile(stream) as archive:
        if MANIFEST not in archive.namelist():
            return None

        def decode(value):
            if value is None or type(value) in (str, bool, int, float):
                return value
            kind, contents = value
            if kind == "list":
                return [decode(item) for item in contents]
            if kind == "tuple":
                return tuple(decode(item) for item in contents)
            if kind == "dict":
                return {decode(key): decode(item) for key, item in contents}
            if kind == "ordered":
                items, metadata = contents
                result = OrderedDict((decode(key), decode(item)) for key, item in items)
                if metadata is not None:
                    result._metadata = decode(metadata)
                return result
            if kind == "tensor":
                entry, name, shape = contents
                dtype = TENSOR_DTYPES.get(name)
                if dtype is None:
                    raise ValueError(f"type de tenseur inconnu : {name}")
                array = np.frombuffer(archive.read(entry), dtype=np.uint8).copy()
                if not array.size:
                    return torch.empty(0, dtype=dtype).reshape(shape)
                return torch.from_numpy(array).view(dtype).reshape(shape)
            if kind == "array":
                entry, name, shape = contents
                dtype = np.dtype(name)
                if dtype.kind not in "biufc":
                    raise ValueError(f"type de tableau interdit : {name}")
                return np.frombuffer(archive.read(entry), dtype=dtype).copy().reshape(shape)
            raise ValueError(f"type de donnée de checkpoint inconnu : {kind}")

        payload = decode(json.loads(archive.read(MANIFEST)))
        if not isinstance(payload, dict):
            raise ValueError("le checkpoint doit contenir un dictionnaire")
        return payload
