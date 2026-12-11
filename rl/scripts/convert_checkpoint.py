"""Convert a legacy PyTorch checkpoint into Beastpact's data-only format."""

import argparse
from pathlib import Path

from samstone_rl.utils.checkpoints import load_checkpoint, save_checkpoint


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if args.destination.resolve() == args.source.resolve() or args.destination.exists():
        parser.error("la destination doit être un fichier distinct et absent")
    try:
        payload = load_checkpoint(args.source)
        save_checkpoint(args.destination, payload)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Checkpoint converti : {args.destination}")


if __name__ == "__main__":
    main()
