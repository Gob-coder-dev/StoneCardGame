from __future__ import annotations

import os

import numpy as np
import pytest

from samstone_rl.bridge.godot_process import GodotProcess
from samstone_rl.envs.samstone_env import DEFAULT_CONFIG, SamStoneEnv
from samstone_rl.fast_engine import FastEngineBridge, FastSimulator, StoneCatalog
from samstone_rl.fast_engine.core import _other
from samstone_rl.fast_engine.geometry import BOARD_SIZE, DELTAS, RAYS, SIDE_INDEX
from samstone_rl.fast_engine.preview import PreviewRandom, preview_seed
from samstone_rl.fast_engine.state import BattleStone, Cell, FastState


def test_adjacent_miasma_only_marks_enemies_present_at_cast():
    from samstone_rl.batch_engine.catalog import NumericStoneCatalog
    from samstone_rl.batch_engine.encoding import DirectStateEncoder
    from samstone_rl.vector_engine.tactical import VectorTacticalEvaluator

    simulator = FastSimulator()
    state = FastState(simulator.catalog, gods={1: "nerava", 2: "kharun"})
    simulator.state = state
    state.hands = {1: ["porte_fievre_n1"], 2: ["avortons_des_caves_n1"]}
    target_id = "avortons_des_caves_n2"
    target = BattleStone.from_definition(target_id, simulator.catalog.definition(target_id), 1)
    state.board[6] = Cell(stone_id=target_id, stone=target, owner=2, placed_by=2)
    state.next_instance_id = 2
    state.empty_playable_cells -= 1

    cast = simulator.apply_move(state, 1, 1, "porte_fievre_n1", 1)
    hit = cast["attacks"][0]["hits"][0]
    assert (hit["attack"], hit["defense"], hit["success"]) == (1, 1, False)
    assert target.miasma_weakness == 1

    state.current_player = 2
    numeric = NumericStoneCatalog.from_catalog(simulator.catalog)
    mask = DirectStateEncoder(numeric).action_mask(state, 2)
    vector = VectorTacticalEvaluator(numeric).evaluate([simulator], [2], mask[None, :])
    assert vector[0, 1] == pytest.approx(simulator.tactical_action_scores(2)[1])

    arrival = simulator.apply_move(state, 0, 1, "avortons_des_caves_n1", 2)
    assert not arrival["effects"] and state.board[1].stone.miasma_weakness == 0
    assert target.miasma_weakness == 1


@pytest.mark.parametrize(
    ("caster", "row", "col", "direction", "strength"),
    [
        ("porte_fievre_n1", 1, 2, "right", 1),
        ("griffe_septique_n3", 1, 0, "left", 4),
        ("crache_cendre_n4", 2, 1, "bottom", 4),
    ],
)
def test_miasma_survives_target_capture_and_ends_on_source_capture(
    caster, row, col, direction, strength
):
    from samstone_rl.batch_engine.catalog import NumericStoneCatalog
    from samstone_rl.batch_engine.encoding import DirectStateEncoder
    from samstone_rl.vector_engine.tactical import VectorTacticalEvaluator

    simulator = FastSimulator()
    state = FastState(simulator.catalog, gods={1: "nerava", 2: "nerava"})
    simulator.state = state
    state.hands = {1: [caster], 2: ["avortons_des_caves_n1"]}
    target_id = "avortons_des_caves_n2"
    target = BattleStone.from_definition(target_id, simulator.catalog.definition(target_id), 1)
    defense_side = SIDE_INDEX[{"right": "left", "left": "right", "bottom": "top"}[direction]]
    target.base[defense_side] = strength
    index = BOARD_SIZE * row + col
    state.board[index] = Cell(stone_id=target_id, stone=target, owner=2, placed_by=2)
    state.next_instance_id = 2
    state.empty_playable_cells -= 1

    numeric = NumericStoneCatalog.from_catalog(simulator.catalog)
    mask = DirectStateEncoder(numeric).action_mask(state, 1)
    vector = VectorTacticalEvaluator(numeric).evaluate([simulator], [1], mask[None, :])
    assert vector[0, 5] == pytest.approx(simulator.tactical_action_scores(1)[5])

    move = simulator.apply_move(state, 1, 1, caster, 1)
    assert len(move["captures"]) == 1 and state.board[index].owner == 1
    assert target.defense(defense_side) == strength - 1
    state.board[index].owner = 2
    assert not simulator._update_miasma(state, row, col)
    assert target.defense(defense_side) == strength - 1
    state.board[5].owner = 2
    state.board[5].stone.miasma_targets = 0
    assert simulator._update_miasma(state, 0, 0)[0]["type"] == "weakness_expired"
    assert target.defense(defense_side) == strength


def test_swarm_capture_keeps_existing_faces_and_retracts_only_lost_donor():
    simulator = FastSimulator()
    state = FastState(simulator.catalog, gods={1: "sylkha", 2: "kharun"})
    state.hands[1] = ["tisse_griffe_n3", "larve_dancrage_n3"]
    for index, name, owner in ((4, "nud_vivant_n3", 1), (6, "avortons_des_caves_n3", 2)):
        stone = BattleStone.from_definition(
            name, simulator.catalog.definition(name), state.next_instance_id
        )
        state.next_instance_id += 1
        state.board[index] = Cell(stone_id=name, stone=stone, owner=owner, placed_by=owner)
        state.empty_playable_cells -= 1
    result = simulator.apply_move(state, 1, 1, "tisse_griffe_n3", 1)
    source = state.board[5].stone
    assert result["attacks"][0]["hits"][0]["attack"] == 4
    assert state.board[6].owner == 1
    assert source.swarm[SIDE_INDEX["right"]] == 2
    branch = state.clone()
    simulator.apply_move(branch, 0, 1, "larve_dancrage_n3", 1)
    cloned = branch.board[5].stone
    kept = {donor: cloned.swarm_placements[donor] for donor in source.swarm_placements}
    assert kept == source.swarm_placements
    assert len(cloned.swarm_placements) == len(source.swarm_placements) + 1
    branch.board[1].owner = 2
    simulator._recalculate_swarm(branch)
    assert cloned.swarm == source.swarm
    assert cloned.swarm_placements == source.swarm_placements


ALL_SCENARIOS = (
    (
        "veskar",
        [
            "devoracle_n3",
            "griffe_a_jetons_n3",
            "sou_ricanant_n3",
            "croupier_manchot_n2",
            "jumeau_de_cuivre_n2",
            "valet_a_lenvers_n2",
            "avortons_des_caves_n2",
            "le_voyeur_n1",
        ],
    ),
    (
        "nerava",
        [
            "porte_fievre_n2",
            "crache_cendre_n2",
            "clochelet_malade_n2",
            "machoire_moisie_n2",
            "veuve_des_spores_n1",
            "griffe_septique_n1",
            "le_nud_hurlant_n1",
            "devoreur_de_lanternes_n1",
        ],
    ),
    (
        "kharun",
        [
            "eclat_cuirasse_n2",
            "heaume_errant_n2",
            "carapace_vide_n2",
            "osselet_blinde_n2",
            "chevalier_sans_visage_n1",
            "golem_de_faience_n1",
            "avortons_des_caves_n2",
            "le_sac_a_murmures_n2",
        ],
    ),
    (
        "ilyr",
        [
            "longuepine_n3",
            "bouche_arbalete_n2",
            "echassier_des_brumes_n3",
            "veilleur_bifurque_n2",
            "lil_empale_n1",
            "la_croisee_des_regards_n1",
            "avortons_des_caves_n3",
            "le_voyeur_n1",
        ],
    ),
    (
        "sylkha",
        [
            "nud_vivant_n3",
            "bourgeon_mordant_n3",
            "mante_des_racines_n2",
            "porte_nid_n2",
            "fourmilion_des_nerfs_n2",
            "la_nourrice_nouee_n1",
            "avortons_des_caves_n2",
            "devoreur_de_lanternes_n2",
        ],
    ),
    (
        "enigma",
        [
            "collecteur_de_dents_n4",
            "depeceur_rampant_n4",
            "recycleur_thoracique_n3",
            "porte_greffes_n2",
            "le_demonteur_n2",
            "la_machine_aux_mille_depouilles_n1",
            "avortons_des_caves_n3",
            "le_voyeur_n1",
        ],
    ),
)


def _definition_sides(values):
    return [int(values.get(side, 0)) for side in ("top", "bottom", "left", "right")]


def _reference_reply_profile(simulator, state, player):
    played = {
        simulator.catalog.lineage(cell.stone_id)
        for cell in state.board
        if cell.placed_by == player and cell.stone_id
    }
    possible = [
        stone_id
        for stone_id in simulator.catalog.stones_for_god(state.gods[player])
        if simulator.catalog.lineage(stone_id) not in played
    ]
    adjacent = [0] * 4
    ranged = [0] * 4
    for stone_id in possible:
        definition = simulator.catalog.definition(stone_id)
        normal = _definition_sides(definition.get("blades", {}))
        long = _definition_sides(definition.get("long_blades", {}))
        random_bonus = int(definition.get("random_blades", 0))
        variants = [(normal, long)]
        axis = str(definition.get("coin_flip", ""))
        if axis:
            flipped_normal, flipped_long = normal.copy(), long.copy()
            first, second = (2, 3) if axis == "horizontal" else (0, 1)
            flipped_normal[first], flipped_normal[second] = (
                flipped_normal[second],
                flipped_normal[first],
            )
            flipped_long[first], flipped_long[second] = (flipped_long[second], flipped_long[first])
            variants.append((flipped_normal, flipped_long))
        for variant_normal, variant_long in variants:
            for side in range(4):
                ranged[side] = max(ranged[side], variant_long[side])
                adjacent[side] = max(
                    adjacent[side], variant_normal[side] + variant_long[side] + random_bonus
                )
    return tuple(adjacent), tuple(ranged), bool(state.hands[player]) and bool(possible)


def _reference_reply_threat(simulator, state, player):
    adjacent, ranged, has_cards = _reference_reply_profile(simulator, state, player)
    if not has_cards:
        return 0.0
    best = 0
    for index, cell in enumerate(state.board):
        if cell.cell_type == -1 or cell.owner != 0:
            continue
        row, col = divmod(index, 4)
        captures = sum(
            _legacy_directional_reply_captures(
                state, row, col, player, side, adjacent[side], ranged[side]
            )
            for side in range(4)
        )
        best = max(best, captures)
    return float(best)


def _legacy_directional_reply_captures(state, row, col, player, side, adjacent, ranged_):
    if adjacent <= 0:
        return 0
    delta_row, delta_col = DELTAS[side]
    captures = 0
    for distance in range(1, BOARD_SIZE + 1):
        target_row = row + delta_row * distance
        target_col = col + delta_col * distance
        if not (0 <= target_row < BOARD_SIZE and 0 <= target_col < BOARD_SIZE):
            break
        if distance > 1 and ranged_ <= 0:
            break
        cell = state.board[target_row * BOARD_SIZE + target_col]
        if cell.cell_type == -1:
            break
        if cell.owner in (0, player) or cell.stone is None:
            continue
        strength = adjacent if distance == 1 else ranged_
        success = strength > cell.stone.defense((1, 0, 3, 2)[side])
        captures += int(success)
        if not success or ranged_ <= 0:
            break
    return captures


def test_precomputed_board_rays_match_the_board_geometry():
    assert RAYS[0] == ((), (4, 8, 12), (), (1, 2, 3))
    assert RAYS[5] == ((1,), (9, 13), (4,), (6, 7))
    assert all(len(cell_rays) == 4 for cell_rays in RAYS)


def _reference_move_value(simulator, state, move):
    definition = simulator.catalog.definition(str(move["stone_id"]))
    stochastic = bool(definition.get("random_blades", 0) or definition.get("coin_flip", ""))
    samples = 4 if stochastic else 1
    total = 0.0
    for sample in range(samples):
        simulation = state.clone()
        simulation.rng = PreviewRandom(
            preview_seed(str(move["stone_id"]), int(move["row"]), int(move["col"]), sample)
        )
        result = simulator.apply_move(
            simulation,
            int(move["row"]),
            int(move["col"]),
            str(move["stone_id"]),
            state.current_player,
        )
        total += len(result["captures"])
        total -= _reference_reply_threat(simulator, simulation, _other(state.current_player))
    return total / samples


def test_catalog_flattens_all_variants_and_preserves_training_cards():
    catalog = StoneCatalog()
    assert len(catalog.definitions) > 100
    assert set(catalog.gods) == {"veskar", "nerava", "kharun", "ilyr", "sylkha", "enigma"}
    assert catalog.definition("devoracle_n3")["lineage_id"] == "devoracle"
    assert catalog.definition("devoracle_n3")["level"] == 3
    assert catalog.affinity("devoracle_n3") == "veskar"


@pytest.mark.parametrize("agent_player", [1, 2])
def test_fast_gym_environment_completes_seeded_matches(agent_player):
    env = SamStoneEnv(backend="python", agent_player=agent_player)
    rng = np.random.default_rng(19 + agent_player)
    try:
        for seed in range(10):
            _observation, info = env.reset(seed=seed + 1)
            terminated = False
            while not terminated:
                legal = np.flatnonzero(info["action_mask"])
                assert legal.size > 0
                _observation, _reward, terminated, truncated, info = env.step(
                    int(rng.choice(legal))
                )
                assert not truncated
            assert info["episode"]["turns"] in (14, 15, 16)
            assert info["episode"]["score"] + info["episode"]["opponent_score"] in (14, 15, 16)
    finally:
        env.close()


def test_fast_profile_opponent_is_seeded_and_legal():
    first = SamStoneEnv(backend="python")
    second = SamStoneEnv(backend="python")
    try:
        options = {"config": {"blocked": [[0, 0]], "first_player": 2}}
        observation_a, info_a = first.reset(seed=991, options=options)
        observation_b, info_b = second.reset(seed=991, options=options)
        assert np.array_equal(observation_a, observation_b)
        assert np.array_equal(info_a["action_mask"], info_b["action_mask"])
    finally:
        first.close()
        second.close()


def test_optimized_profile_scores_match_full_swarm_simulation():
    deck = [
        "nud_vivant_n3",
        "bourgeon_mordant_n3",
        "mante_des_racines_n2",
        "porte_nid_n2",
        "fourmilion_des_nerfs_n2",
        "la_nourrice_nouee_n1",
        "avortons_des_caves_n2",
        "devoreur_de_lanternes_n2",
    ]
    simulator = FastSimulator()
    simulator.reset(
        {
            "seed": 83,
            "first_player": 1,
            "blocked": [],
            "human_god": "sylkha",
            "ai_god": "sylkha",
            "human_deck": deck,
            "ai_deck": deck,
        }
    )
    state = simulator.state
    assert state is not None
    for turn in range(8):
        moves = simulator.legal_actions()
        for move in moves[:24]:
            optimized = simulator._move_value(state, move, False)
            child = state.clone()
            full = simulator.apply_move(
                child, move["row"], move["col"], move["stone_id"], state.current_player
            )
            assert optimized == len(full["captures"])
        simulator.step(moves[turn % len(moves)])


def test_anticipation_does_not_read_the_opponents_hidden_cards():
    simulator = FastSimulator()
    simulator.reset({**DEFAULT_CONFIG, "seed": 337, "first_player": 1, "blocked": [[0, 0]]})
    state = simulator.state
    assert state is not None
    move = simulator.legal_actions()[0]
    baseline = simulator._move_value(state, move, True)
    replacement = [
        stone_id
        for stone_id in simulator.catalog.stones_for_god("veskar")
        if stone_id not in state.hands[2]
    ][: len(state.hands[2])]
    assert len(replacement) == len(state.hands[2])
    state.hands[2] = replacement
    assert simulator._move_value(state, move, True) == baseline


@pytest.mark.parametrize(("god", "deck"), ALL_SCENARIOS)
def test_cached_reply_profiles_match_the_uncached_reference(god, deck):
    simulator = FastSimulator()
    simulator.reset(
        {
            "seed": 9871,
            "first_player": 1,
            "blocked": [[0, 0], [3, 3]],
            "human_god": god,
            "ai_god": god,
            "human_deck": deck,
            "ai_deck": deck,
        }
    )
    for turn in range(6):
        state = simulator.state
        assert state is not None
        for player in (1, 2):
            expected_adjacent, expected_ranged, has_cards = _reference_reply_profile(
                simulator, state, player
            )
            profile = simulator._reply_threat_profile(state, player)
            assert profile.adjacent == expected_adjacent
            assert profile.ranged == expected_ranged
            assert profile.has_cards == has_cards
            assert simulator._public_reply_threat(state, player, profile) == (
                _reference_reply_threat(simulator, state, player)
            )
        moves = simulator.legal_actions()
        simulator.step(moves[(turn * 13) % len(moves)])


@pytest.mark.parametrize(("god", "deck"), ALL_SCENARIOS)
def test_cached_anticipation_keeps_move_values_exact(god, deck):
    simulator = FastSimulator()
    simulator.reset(
        {
            "seed": 3367,
            "first_player": 2,
            "blocked": [[1, 1]],
            "human_god": god,
            "ai_god": god,
            "human_deck": deck,
            "ai_deck": deck,
        }
    )
    state = simulator.state
    assert state is not None
    profile = simulator._reply_threat_profile(state, _other(state.current_player))
    for move in simulator.legal_actions()[:12]:
        assert simulator._move_value(state, move, True, profile) == (
            _reference_move_value(simulator, state, move)
        )


def test_reply_profile_cache_is_shared_and_bounded_by_public_state():
    catalog = StoneCatalog()
    first = FastSimulator(catalog)
    second = FastSimulator(catalog)
    assert first._reply_threat_cache is second._reply_threat_cache
    first.reset({**DEFAULT_CONFIG, "seed": 17, "first_player": 1, "blocked": []})
    state = first.state
    assert state is not None
    before = first._reply_threat_cache.cache_info()
    original = first._reply_threat_profile(state, 2)
    repeated = first._reply_threat_profile(state, 2)
    after = first._reply_threat_cache.cache_info()
    assert original is repeated
    assert after.hits == before.hits + 1


DETERMINISTIC_SCENARIOS = (
    (
        "kharun",
        [
            "eclat_cuirasse_n2",
            "heaume_errant_n2",
            "carapace_vide_n2",
            "osselet_blinde_n2",
            "chevalier_sans_visage_n1",
            "golem_de_faience_n1",
            "avortons_des_caves_n2",
            "le_sac_a_murmures_n2",
        ],
    ),
    (
        "nerava",
        [
            "porte_fievre_n2",
            "crache_cendre_n2",
            "clochelet_malade_n2",
            "machoire_moisie_n2",
            "veuve_des_spores_n1",
            "griffe_septique_n1",
            "le_nud_hurlant_n1",
            "devoreur_de_lanternes_n1",
        ],
    ),
    (
        "ilyr",
        [
            "longuepine_n3",
            "bouche_arbalete_n2",
            "echassier_des_brumes_n3",
            "veilleur_bifurque_n2",
            "lil_empale_n1",
            "la_croisee_des_regards_n1",
            "avortons_des_caves_n3",
            "le_voyeur_n1",
        ],
    ),
)


@pytest.mark.skipif(not os.environ.get("GODOT_BIN"), reason="GODOT_BIN non defini")
@pytest.mark.parametrize(("god", "deck"), DETERMINISTIC_SCENARIOS)
def test_fast_engine_matches_godot_on_deterministic_full_match(god, deck):
    config = dict(DEFAULT_CONFIG)
    config.update(
        {
            "seed": 77123,
            "first_player": 1,
            "blocked": [[0, 0]],
            "human_god": god,
            "ai_god": god,
            "human_deck": deck,
            "ai_deck": deck,
        }
    )
    fast = FastEngineBridge()
    with GodotProcess() as godot:
        fast_result = fast.reset(config, 1)
        godot_result = godot.reset(config, 1)
        _assert_public_state_equal(fast_result, godot_result)
        turn = 0
        while not fast_result["observation"]["is_game_over"]:
            assert fast_result["legal_actions"] == godot_result["legal_actions"]
            action = fast_result["legal_actions"][turn % len(fast_result["legal_actions"])]
            fast_result = fast.step(action, 1)
            godot_result = godot.step(action, 1)
            _assert_public_state_equal(fast_result, godot_result)
            turn += 1
    fast.close()


def _assert_public_state_equal(fast: dict, godot: dict) -> None:
    assert fast["observation"] == godot["observation"]
    assert fast.get("captures", []) == godot.get("captures", [])
