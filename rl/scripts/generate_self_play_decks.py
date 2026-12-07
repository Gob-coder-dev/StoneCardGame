"""Generate a self-play configuration with disjoint, equal-budget deck pools."""

import argparse
from pathlib import Path

import numpy as np
import yaml

from samstone_rl.bridge.godot_process import GodotProcess
from samstone_rl.decks.catalog import DeckCatalog
from samstone_rl.decks.generator import DeckGenerator
from samstone_rl.training.self_play_decks import DECK_POOLS, FAMILY_COUNTS, validate_deck_pools
from samstone_rl.utils.checkpoints import atomic_text


class DeckList(list):
    """Keep one readable line per deck in the generated configuration."""


class ConfigDumper(yaml.SafeDumper):
    pass


ConfigDumper.add_representer(
    DeckList,
    lambda dumper, deck: dumper.represent_sequence("tag:yaml.org,2002:seq", deck, flow_style=True),
)


def make_pool(generator, god, ratio, size, seen, rng, budget):
    catalog = generator.catalog
    decks = []
    for _ in range(128 * size):
        template = generator.random_candidate(god, rng).stone_ids
        deck = generator.match_budget(god, template, budget, family_size=int(ratio))
        identity = catalog.canonicalize(deck)
        if identity not in seen:
            seen.add(identity)
            decks.append(DeckList(deck))
            if len(decks) == size:
                return decks
    raise ValueError(f"pas assez de compositions distinctes pour {god}, ratio {ratio}/8")


def cover_family(generator, god, pools, seen, budgets):
    """Include every form in the short adaptation pool, even the cheaper variants."""
    catalog = generator.catalog
    covered = {card for decks in pools.values() for deck in decks for card in deck}
    for form in catalog.variants.values():
        if form.affinity != god or form.stone_id in covered:
            continue
        for ratio, decks in sorted(pools.items()):
            for deck in decks:
                slot = next(
                    (
                        i
                        for i, card in enumerate(deck)
                        if catalog.variants[card].lineage_id == form.lineage_id
                    ),
                    next(
                        i for i, card in enumerate(deck) if catalog.variants[card].affinity == god
                    ),
                )
                template = [*deck]
                template[slot] = form.stone_id
                try:
                    fitted = generator.match_budget(
                        god,
                        template,
                        budgets[ratio],
                        family_size=int(ratio),
                        required_card=form.stone_id,
                    )
                except ValueError:
                    continue
                identity = catalog.canonicalize(fitted)
                if identity not in seen:
                    seen.add(identity)
                    covered.update(fitted)
                    decks.append(DeckList(fitted))
                    break
            if form.stone_id in covered:
                break
        if form.stone_id not in covered:
            raise ValueError(f"forme sans deck d'entrainement: {form.stone_id}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", type=Path, default=Path("configs/self_play.yaml"))
    parser.add_argument("--output", type=Path, default=Path("runs/self_play_decks.yaml"))
    parser.add_argument("--seed", type=int, default=82731)
    parser.add_argument("--only-god", action="append", help="dieu a recomposer, option repetable")
    parser.add_argument("--adaptation-updates", type=int, help="budget court de self-play")
    parser.add_argument(
        "--adaptation-only", action="store_true", help="aucune tentative de promotion"
    )
    parser.add_argument("--exclude-previous", action="store_true")
    parser.add_argument("--include-pure", action="store_true")
    parser.add_argument(
        "--ratio-budget", nargs=2, action="append", metavar=("RATIO", "BUDGET"), default=[]
    )
    args = parser.parse_args()
    if (args.exclude_previous or args.ratio_budget) and not args.only_god:
        parser.error("--exclude-previous et --ratio-budget exigent --only-god")
    if args.ratio_budget and len(args.only_god) != 1:
        parser.error("--ratio-budget exige exactement un dieu")
    if args.adaptation_updates is not None and (args.adaptation_updates <= 0 or not args.only_god):
        parser.error("--adaptation-updates exige un budget positif et au moins un dieu")
    if args.adaptation_only and args.adaptation_updates is None:
        parser.error("--adaptation-only exige --adaptation-updates")
    config = yaml.safe_load(args.base.read_text(encoding="utf-8"))
    config["output_dir"] = f"runs/{args.output.stem}"
    if not args.only_god:
        config["self_play"]["seed_base"] = 6200000000000
    env = config["environment"]
    with GodotProcess(godot_path=env.get("godot_path")) as bridge:
        catalog = DeckCatalog(bridge.deck_catalog())
    generator = DeckGenerator(catalog)
    rng = np.random.default_rng(args.seed)
    if args.only_god and set(args.only_god) - {s["god"] for s in env["scenarios"]}:
        parser.error("--only-god absent de la configuration source")
    if args.only_god and any(
        key not in scenario for scenario in env["scenarios"] for key in DECK_POOLS
    ):
        parser.error("--only-god exige une configuration source avec des pools de decks varies")
    if args.adaptation_updates is not None:
        limit = args.adaptation_updates
        promotion_delay = limit + int(args.adaptation_only)
        ppo = config["ppo"]
        ppo["total_timesteps"] = limit * ppo["rollout_steps"] * ppo["num_envs"]
        config["self_play"].update(
            target_promotions=1,
            minimum_updates_between_attempts=promotion_delay,
            maximum_updates_without_promotion=promotion_delay,
            training_god_weights={god: 2 for god in args.only_god},
        )
    for scenario in env["scenarios"]:
        god = scenario["god"]
        if args.only_god and god not in args.only_god:
            for name in DECK_POOLS:
                scenario[name] = {
                    ratio: [DeckList(deck) for deck in decks]
                    for ratio, decks in scenario[name].items()
                }
            scenario["deck"] = scenario["training_decks"]["6"][0]
            continue
        ratios = ("8", *FAMILY_COUNTS) if args.include_pure else FAMILY_COUNTS
        budgets = {
            ratio: (
                generator.viable_budget(god, int(ratio), 20)
                if args.include_pure
                else generator.maximum_budget(god, int(ratio))
            )
            for ratio in ratios
        }
        for ratio, value in args.ratio_budget:
            budget = float(value)
            if ratio not in budgets or not 0 < budget <= budgets[ratio]:
                parser.error(f"budget indisponible pour le ratio {ratio}/8")
            budgets[ratio] = budget
        explicit_budgets = {
            ratio: cost for ratio, cost in budgets.items() if cost != catalog.deck_budget
        }
        if explicit_budgets:
            scenario["deck_budgets"] = explicit_budgets
        else:
            scenario.pop("deck_budgets", None)
        seen = {catalog.canonicalize(scenario["deck"])}
        if args.exclude_previous:
            seen.update(
                catalog.canonicalize(deck)
                for name in DECK_POOLS
                for decks in scenario[name].values()
                for deck in decks
            )
        previous_count = len(seen)
        for name, count in zip(DECK_POOLS, (4, 2, 2), strict=True):
            scenario[name] = {
                ratio: make_pool(generator, god, ratio, count, seen, rng, budgets[ratio])
                for ratio in ratios
            }
        if args.adaptation_updates is not None:
            cover_family(generator, god, scenario["training_decks"], seen, budgets)
        scenario["deck"] = scenario["training_decks"]["6"][0]
        print(f"{god}: {len(seen) - previous_count} decks", flush=True)
    validate_deck_pools(env)
    header = f"# Generated by generate_self_play_decks.py with seed {args.seed}.\n"
    args.output.parent.mkdir(parents=True, exist_ok=True)
    atomic_text(
        args.output, header + yaml.dump(config, Dumper=ConfigDumper, sort_keys=False, width=200)
    )
    print(f"Configuration validee par Godot: {args.output}", flush=True)


if __name__ == "__main__":
    main()
