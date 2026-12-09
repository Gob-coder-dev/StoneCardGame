from __future__ import annotations

import hashlib
import json
from dataclasses import asdict, dataclass, replace
from pathlib import Path
from typing import Any

from samstone_rl.bridge.godot_process import GodotProcess
from samstone_rl.decks import DeckCatalog, GodotDeckValidator
from samstone_rl.utils.certification import require_certified
from samstone_rl.utils.checkpoints import atomic_text, file_checksum, load_checkpoint
from samstone_rl.utils.provenance import provenance
from samstone_rl.utils.run_layout import artifact_path

BOSS_GODS = ("veskar", "nerava", "kharun", "ilyr", "sylkha", "enigma")


@dataclass(frozen=True, slots=True)
class BossDeck:
    god_id: str
    stone_ids: tuple[str, ...]
    deck_hash: str
    win_rate: float
    worst_matchup_win_rate: float

    def to_dict(self) -> dict[str, Any]:
        return {**asdict(self), "stone_ids": list(self.stone_ids)}


@dataclass(frozen=True, slots=True)
class BossRoster:
    catalog_checksum: str
    policy_checksum: str
    self_play_checkpoint: str
    decks: tuple[BossDeck, ...]
    source_checksums: dict[str, str]
    engine_checksum: str
    pilot: bool = False
    schema_version: int = 3
    fixed_deck_source: str = ""

    @classmethod
    def load(cls, path: str | Path) -> BossRoster:
        source = Path(path).resolve()
        payload = json.loads(source.read_text(encoding="utf-8"))
        version = payload.get("schema_version")
        if version not in (2, 3):
            raise ValueError("version de registre de boss incompatible")
        decks = tuple(
            BossDeck(
                str(item["god_id"]),
                tuple(str(value) for value in item["stone_ids"]),
                str(item["deck_hash"]),
                float(item["win_rate"]),
                float(item["worst_matchup_win_rate"]),
            )
            for item in payload["decks"]
        )
        roster = cls(
            str(payload["catalog_checksum"]),
            str(payload["policy_checksum"]),
            str(payload["phase5_checkpoint" if version == 2 else "self_play_checkpoint"]),
            decks,
            {str(key): str(value) for key, value in payload["source_checksums"].items()},
            str(payload["engine_checksum"]),
            payload.get("pilot") is True,
            version,
            str(payload.get("fixed_deck_source", "")),
        )
        roster.validate()
        return roster

    def validate(self) -> None:
        if tuple(item.god_id for item in self.decks) != BOSS_GODS:
            raise ValueError("le registre doit contenir les six dieux dans l'ordre canonique")
        if not self.catalog_checksum or not self.policy_checksum or not self.engine_checksum:
            raise ValueError("checksums catalogue/politique absents")
        if len(self.source_checksums) != len(BOSS_GODS):
            raise ValueError("les six rapports de recherche de decks sont requis")
        if self.fixed_deck_source and not self.pilot:
            raise ValueError("la reutilisation des decks fixes est reservee au pilote")
        for item in self.decks:
            if len(item.stone_ids) != 8 or not item.deck_hash:
                raise ValueError(f"deck invalide pour {item.god_id}")

    def deck(self, god_id: str) -> BossDeck:
        try:
            return next(item for item in self.decks if item.god_id == god_id)
        except StopIteration as exc:
            raise KeyError(god_id) from exc

    def checksum(self) -> str:
        payload = json.dumps(self.to_dict(), sort_keys=True, separators=(",", ":"))
        return hashlib.sha256(payload.encode("utf-8")).hexdigest()

    def to_dict(self) -> dict[str, Any]:
        return {
            "schema_version": self.schema_version,
            "engine_checksum": self.engine_checksum,
            "catalog_checksum": self.catalog_checksum,
            "policy_checksum": self.policy_checksum,
            (
                "phase5_checkpoint" if self.schema_version == 2 else "self_play_checkpoint"
            ): self.self_play_checkpoint,
            "decks": [item.to_dict() for item in self.decks],
            "source_checksums": dict(sorted(self.source_checksums.items())),
            **({"pilot": True} if self.pilot else {}),
            **({"fixed_deck_source": self.fixed_deck_source} if self.fixed_deck_source else {}),
        }


def require_pilot_source(checkpoint: dict) -> None:
    current = provenance()
    recorded = checkpoint.get("provenance", {})
    if not checkpoint.get("self_play") or any(
        recorded.get(key) != current[key]
        for key in ("schema", "content", "game_rules", "feature_schema")
    ):
        raise ValueError(
            "la politique pilote doit provenir de le self-play et des regles actuelles"
        )


def build_boss_roster(
    reports_directory: str | Path,
    self_play_checkpoint: str | Path,
    output_path: str | Path,
    *,
    pilot: bool = False,
    reuse: bool = False,
) -> BossRoster:
    reports = Path(reports_directory).resolve()
    checkpoint = Path(self_play_checkpoint).resolve()
    if not checkpoint.is_file():
        raise FileNotFoundError(checkpoint)
    source = load_checkpoint(checkpoint)
    if pilot:
        require_pilot_source(source)
    else:
        require_certified(source, "self_play", provenance())
    policy_checksum = file_checksum(checkpoint)
    decks: list[BossDeck] = []
    catalog_checksums: set[str] = set()
    engine_checksums: set[str] = set()
    source_checksums: dict[str, str] = {}
    for god_id in BOSS_GODS:
        path = artifact_path(reports, f"deck_search_gate_{god_id}.json")
        if not path.is_file():
            raise FileNotFoundError(path)
        payload = json.loads(path.read_text(encoding="utf-8"))
        if (
            payload.get("version") != 1
            or payload.get("god_id") != god_id
            or (not pilot and (not payload.get("official") or not payload.get("passed")))
        ):
            raise ValueError(f"rapport recherche de decks non officiel ou refuse: {god_id}")
        if payload.get("policy_checksum") != policy_checksum:
            raise ValueError(f"politique differente dans le rapport {god_id}")
        thresholds = payload.get("thresholds", {})
        minimum_win_rate = thresholds.get("minimum_win_rate", 0.55)
        minimum_matchup = thresholds.get("minimum_worst_matchup", 0.40)
        finalists = [
            item
            for item in payload.get("finalists", [])
            if pilot
            or (
                item["win_rate"] >= minimum_win_rate
                and item["worst_matchup_win_rate"] >= minimum_matchup
            )
        ]
        if not finalists:
            raise ValueError(f"aucun deck finaliste admissible pour {god_id}")
        selected = max(
            finalists,
            key=lambda item: (
                float(item["fitness"]),
                float(item["worst_matchup_win_rate"]),
                float(item["win_rate"]),
            ),
        )
        decks.append(
            BossDeck(
                god_id,
                tuple(str(value) for value in selected["stone_ids"]),
                str(selected["deck_hash"]),
                float(selected["win_rate"]),
                float(selected["worst_matchup_win_rate"]),
            )
        )
        catalog_checksums.add(str(payload.get("catalog_checksum", "")))
        engine_checksums.add(str(payload.get("engine_checksum", "")))
        source_checksums[god_id] = file_checksum(path)
    if len(catalog_checksums) != 1 or "" in catalog_checksums:
        raise ValueError("les rapports n'utilisent pas le meme catalogue")
    if len(engine_checksums) != 1 or "" in engine_checksums:
        raise ValueError("les rapports n utilisent pas le meme moteur")
    roster = BossRoster(
        catalog_checksums.pop(),
        policy_checksum,
        str(checkpoint),
        tuple(decks),
        source_checksums,
        engine_checksums.pop(),
        pilot,
    )
    return _write_roster(roster, output_path, reuse)


def build_fixed_boss_roster(
    source_path: str | Path,
    self_play_checkpoint: str | Path,
    output_path: str | Path,
    *,
    reuse: bool = False,
) -> BossRoster:
    """Keep the original decks for a pilot comparison under the current rules."""
    source = BossRoster.load(source_path)
    checkpoint = Path(self_play_checkpoint).resolve()
    require_pilot_source(load_checkpoint(checkpoint))
    with GodotProcess() as bridge:
        catalog = DeckCatalog(bridge.deck_catalog())
        if catalog.checksum != source.catalog_checksum:
            raise ValueError("le registre des decks fixes utilise un autre catalogue")
        candidates = [catalog.candidate(deck.god_id, deck.stone_ids) for deck in source.decks]
        if any(
            candidate.deck_hash != deck.deck_hash
            for candidate, deck in zip(candidates, source.decks, strict=True)
        ):
            raise ValueError("empreinte incorrecte dans le registre des decks fixes")
        GodotDeckValidator(bridge, catalog).require_all_valid(candidates)
        manifest = bridge.engine_manifest()
    engine_checksum = hashlib.sha256(
        json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    roster = replace(
        source,
        policy_checksum=file_checksum(checkpoint),
        self_play_checkpoint=str(checkpoint),
        engine_checksum=engine_checksum,
        pilot=True,
        schema_version=3,
        fixed_deck_source=file_checksum(source_path),
    )
    return _write_roster(roster, output_path, reuse)


def _write_roster(roster: BossRoster, output_path: str | Path, reuse: bool) -> BossRoster:
    roster.validate()
    target = Path(output_path).resolve()
    if reuse and target.is_file():
        existing = BossRoster.load(target)
        if any(
            getattr(existing, key) != getattr(roster, key)
            for key in (
                "catalog_checksum",
                "policy_checksum",
                "decks",
                "source_checksums",
                "engine_checksum",
                "pilot",
                "fixed_deck_source",
            )
        ):
            raise ValueError(
                "le registre existant utilise des resultats differents; choisir un nouveau dossier"
            )
        return existing
    target.parent.mkdir(parents=True, exist_ok=True)
    atomic_text(target, json.dumps(roster.to_dict(), indent=2))
    return roster
