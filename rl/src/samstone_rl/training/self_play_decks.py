"""Choose decks from reproducible training and held-out self-play pools."""

from collections import Counter
from random import Random

from samstone_rl.bridge.godot_process import GodotProcess
from samstone_rl.decks.catalog import DeckCatalog
from samstone_rl.decks.validation import GodotDeckValidator

FAMILY_COUNTS = ("7", "6", "5", "4")
DECK_POOLS = ("training_decks", "validation_decks", "holdout_decks")


def scenario_ratios(scenario):
    return ("8", *FAMILY_COUNTS) if "8" in scenario.get("training_decks", {}) else FAMILY_COUNTS


def validate_deck_pools(environment):
    scenarios = environment["scenarios"]
    if not any(key in case for case in scenarios for key in DECK_POOLS):
        return
    with GodotProcess(godot_path=environment.get("godot_path")) as bridge:
        catalog = DeckCatalog(bridge.deck_catalog())
        candidates = []
        expected_costs = {}
        for scenario in scenarios:
            god = scenario["god"]
            budgets = scenario.get("deck_budgets", {})
            ratios = scenario_ratios(scenario)
            if set(budgets) - set(ratios) or any(
                type(cost) not in (int, float)
                or not 0 < cost <= catalog.deck_budget
                or cost * 4 != round(cost * 4)
                for cost in budgets.values()
            ):
                raise ValueError(f"budgets de deck invalides pour {god}")
            for key in DECK_POOLS:
                pool = scenario.get(key, {})
                if set(pool) != set(ratios) or any(not decks for decks in pool.values()):
                    raise ValueError(f"ratios manquants pour {god} dans {key}")
                for ratio, decks in pool.items():
                    target = budgets.get(ratio, catalog.deck_budget)
                    for deck in decks:
                        candidate = catalog.candidate(god, deck)
                        family = sum(catalog.variants[card].affinity == god for card in deck)
                        if family != int(ratio) or catalog.cost(deck) != target:
                            raise ValueError(f"ratio ou budget invalide pour {god} dans {key}")
                        if candidate.deck_hash in expected_costs:
                            raise ValueError(f"composition dupliquee pour {god} dans {key}")
                        expected_costs[candidate.deck_hash] = target
                        candidates.append(candidate)
            if scenario["deck"] not in scenario["training_decks"]["6"]:
                raise ValueError(f"deck par defaut absent du pool de formation pour {god}")
        validator = GodotDeckValidator(bridge, catalog)
        if any(
            not result.valid or result.cost != expected_costs[result.candidate.deck_hash]
            for result in validator.validate_many(candidates)
        ):
            raise ValueError("Godot a refuse un deck ou son budget")


def training_deck(scenario, rng):
    pool = scenario.get("training_decks")
    if pool is None:
        return scenario["deck"]
    ratios = scenario_ratios(scenario)
    decks = pool[ratios[int(rng.integers(len(ratios)))]]
    return decks[int(rng.integers(len(decks)))]


def assign_match_decks(cases, scenarios, seed, label):
    """Rotate ratios by god and camp, reusing a physical setup on role swaps."""
    pool = "holdout_decks" if label.startswith(("final_", "history_5_")) else "validation_decks"
    if pool not in scenarios[0]:
        return
    rng = Random(seed)
    by_god = [scenario_ratios(scenario) for scenario in scenarios]
    offsets = {
        (i, side): rng.randrange(len(by_god[i]))
        for i in range(len(scenarios))
        for side in ("left", "right")
    }
    orders = {}
    for index, side in offsets:
        for ratio in by_god[index]:
            decks = scenarios[index][pool][ratio]
            orders[index, side, ratio] = rng.sample(decks, len(decks))
    counts = Counter()
    setups = {}
    for case in cases:
        if case["seed"] not in setups:
            setup = {}
            for side in ("left", "right"):
                index = case[side]
                key = (index, side)
                turn = counts[key]
                ratios = by_god[index]
                ratio = ratios[(offsets[key] + turn) % len(ratios)]
                counts[key] += 1
                decks = orders[index, side, ratio]
                setup[f"{side}_deck"] = decks[turn // len(ratios) % len(decks)]
                setup[f"{side}_ratio"] = ratio
            setups[case["seed"]] = setup
        case.update(setups[case["seed"]])
