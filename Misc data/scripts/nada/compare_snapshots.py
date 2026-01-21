import pickle
import re
from argparse import ArgumentParser

import argcomplete
import numpy as np
from tabulate import tabulate

from nada.console import console
from nada.train import TrainingState


def main():
    parser = ArgumentParser("Compare two snapshots")
    parser.add_argument(
        "a",
        type=str,
    ).completer = argcomplete.completers.FilesCompleter(  # pyright: ignore [reportAttributeAccessIssue]
        "*.pickle"
    )
    parser.add_argument(
        "b",
        type=str,
    ).completer = argcomplete.completers.FilesCompleter(  # pyright: ignore [reportAttributeAccessIssue]
        "*.pickle"
    )
    parser.add_argument("--layerwise-feedback", action="store_true")
    parser.add_argument("--print-table", action="store_true")
    parser.add_argument("-s", "--dont-compare-seeds", action="store_true")
    parser.add_argument("-a", "--dont-assert", action="store_true")
    parser.add_argument(
        "-e",
        "--exclude-layers",
        nargs="*",
        type=str,
        help="Case insensitive list of layers to exclude.",
        default=[],
    )

    argcomplete.autocomplete(parser)

    args = parser.parse_args()

    with open(args.a, "rb") as f:
        a: TrainingState = pickle.load(f)
    with open(args.b, "rb") as f:
        b: TrainingState = pickle.load(f)

    if not args.dont_compare_seeds:
        np.testing.assert_equal(a.seed, b.seed)

    table_entries = []
    for name, a_pgs in a.params.items():
        if not any(skip.lower() in name.lower() for skip in args.exclude_layers):
            b_pgs = b.params[name]
            print(f"Checking layer {name}... ", end="")
            mean_diffs = []
            var_diffs = []
            max_abs_diffs = []

            for pg, a_pg, b_pg in zip(["Parameter", "Gradient"], a_pgs, b_pgs):
                for i, (a_param, b_param) in enumerate(zip(a_pg, b_pg, strict=True)):
                    if not args.dont_assert:
                        np.testing.assert_equal(a_param, b_param)
                    if args.print_table:
                        mean_diffs.append(np.mean(a_param) - np.mean(b_param))
                        var_diffs.append(np.var(a_param) - np.var(b_param))
                        max_abs_diffs.append(np.max(np.abs(a_param - b_param)))
                    if args.layerwise_feedback:
                        if not np.all(a_param == b_param):
                            console.print(f"Failed {pg} #{i}; ", end="")
            table_entries.append([name, [mean_diffs], [var_diffs], [max_abs_diffs]])
            print(f" Done.")

    if args.print_table:
        table_entries.sort(
            key=lambda x: [
                int(text) if text.isdigit() else text.lower()
                for text in re.split("([0-9]+)", x[0])
            ]
        )
        max_vals = [
            max(max(max(entry[i]) for entry in table_entries)) for i in range(1, 4)
        ]
        table_entries.append(["Max Vals"] + max_vals)

        print(
            tabulate(
                table_entries,
                headers=[
                    "Name",
                    "mean(a) - mean(b)",
                    "var(a) - var(b)",
                    "max(abs(a-b))",
                ],
            )
        )


if __name__ == "__main__":
    main()
