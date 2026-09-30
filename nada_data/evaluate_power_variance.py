#!/usr/bin/env python3
"""CLI for the FPGA power-measurement analysis (see nada.power_eval)."""

import argparse

from nada.power_eval import run


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "folder", type=str, help="Folder with the .json measurement files"
    )
    parser.add_argument(
        "--no-switch",
        action="store_true",
        help="Exclude the network switch from the power totals",
    )
    parser.add_argument(
        "--whole-build-name",
        action="store_true",
        help="Show one whole-build-name column instead of model_name + build_variant",
    )
    args = parser.parse_args()
    run(args.folder, args.no_switch, args.whole_build_name)


if __name__ == "__main__":
    main()
