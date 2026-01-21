# PYTHON_ARGCOMPLETE_OK
import argparse
import pickle
import re
from pathlib import Path
from typing import Any, cast

import argcomplete
import numpy as np

from nada.train import TrainingState


def inspect_params(
    snapshot,
    max_per_layer,
    max_absolute,
    print_table,
    exclude_layers,
):
    from tabulate import tabulate

    with open(snapshot, "rb") as f:
        data: TrainingState = pickle.load(f)
        f.close()
    absolute_max_layer = ""
    absolute_max_param = 0
    absolute_max_param_index = 0

    mean_var_table_entries = []

    for layer, (param, _) in data.params.items():
        if not any(skip.lower() in layer.lower() for skip in exclude_layers):
            param = [
                np.array(item) if isinstance(item, np.floating) else item
                for item in param
            ]
            if param:
                max_params = [np.max(np.abs(p)) for p in param]
                if max_per_layer:
                    print(f"{layer}: {['{:.2E}'.format(p) for p in max_params]}")
                if print_table:
                    mean = [np.mean(p) for p in param]
                    var = [np.var(p) for p in param]
                    elements_count = sum([p.size for p in param])
                    mean_var_table_entries.append(
                        [
                            layer,
                            elements_count,
                            ["{:.2E}".format(m) for m in mean],
                            ["{:.2E}".format(v) for v in var],
                        ]
                    )
                if absolute_max_param < max(max_params):
                    absolute_max_param = max(max_params)
                    absolute_max_layer = layer
                    absolute_max_param_index = max_params.index(absolute_max_param)
    if print_table:
        mean_var_table_entries.sort(
            key=lambda x: [
                int(text) if text.isdigit() else text.lower()
                for text in re.split("([0-9]+)", x[0])
            ]
        )
        print(
            tabulate(
                mean_var_table_entries, headers=["Layer", "#Params", "Mean", "Variance"]
            )
        )

    if max_absolute:
        print(
            f"Absolute max layer: {absolute_max_layer}: {'{:.2E}'.format(absolute_max_param)} @ {absolute_max_param_index}"
        )


def get_accuracies_and_losses(
    state: TrainingState,
) -> dict[str, tuple[list[float], list[float]]]:
    ret = {}
    for name, log in zip(["train", "val"], [state.train_log, state.val_log]):
        if not log:
            continue
        for device in set(l.device for l in log):
            dev_log = [l for l in log if l.device == device]
            if not dev_log:
                continue
            epochs = [le.epoch for le in dev_log]

            # accuracy
            accuracies = [[] for _ in range(max(epochs) + 1)]
            for a, e in zip([le.accuracy for le in dev_log], epochs):
                accuracies[e].append(a)
            accuracies = [float(np.mean(a)) if a else float("nan") for a in accuracies]

            # losses
            losses = [[] for _ in range(max(epochs) + 1)]
            for lv, e in zip([le.loss for le in dev_log], epochs):
                losses[e].append(lv)
            losses = [float(np.mean(l)) if l else float("nan") for l in losses]

            ret[f"{name}_{device}"] = (accuracies, losses)
    return ret


def plot_accuracies(snapshot):
    with open(snapshot, "rb") as f:
        data: TrainingState = pickle.load(f)
        f.close()
    import matplotlib.axes
    import matplotlib.pyplot as plt

    def plot_accuracies_and_losses(
        accuracies_and_losses: dict[str, tuple[list[float], list[float]]]
    ) -> None:
        fig, axs = plt.subplots(2)
        assert not isinstance(axs, matplotlib.axes.Axes)  # Not one, but multiple axes
        max_acc = 0.0
        max_loss = 0.0
        for name, (acc, loss) in accuracies_and_losses.items():
            x = list(range(len(acc)))
            y = [value for value in acc]
            x_filtered = [x[i] for i in range(len(y)) if not np.isnan(y[i])]
            y_filtered = [y[i] for i in range(len(y)) if not np.isnan(y[i])]
            max_acc = max(max_acc, max(y_filtered))
            axs[0].plot(x_filtered, y_filtered, label=f"{name} accuracy")

            x = list(range(len(loss)))
            y = [value for value in loss]
            x_filtered = [x[i] for i in range(len(y)) if not np.isnan(y[i])]
            y_filtered = [y[i] for i in range(len(y)) if not np.isnan(y[i])]
            max_loss = max(max_loss, max(y_filtered))
            axs[1].plot(x_filtered, y_filtered, label=f"{name} loss")

        axs[0].set_title("Accuracy")
        axs[0].legend()
        axs[0].set_ylim([0, 1.1 * max_acc])
        axs[0].grid()

        axs[1].set_title("Loss")
        axs[1].legend()
        axs[1].set_ylim([0, 1.1 * max_loss])
        axs[1].grid()

        print(max_acc, max_loss)
        plt.show()

    plot_accuracies_and_losses(get_accuracies_and_losses(data))


def main():
    parser = argparse.ArgumentParser("Load log file for debugging")
    info_arg = parser.add_argument("snapshot", type=Path, help="snapshot")
    info_arg = parser.add_argument("--max-per-layer", action="store_true")
    info_arg = parser.add_argument("--print-table", action="store_true")
    info_arg = parser.add_argument("--print-infos", action="store_true")
    info_arg = parser.add_argument("--print-accuracies", action="store_true")
    info_arg = parser.add_argument("--max-absolute", action="store_true")
    info_arg = parser.add_argument(
        "--last-accuracies-are-bigger-than",
        type=float,
        default=None,
        help="Check that last epochs accuracies are above this value",
    )
    info_arg = parser.add_argument(
        "--plot-accuracies", action="store_true", help="Plot accuracies of a snapshot"
    )
    parser.add_argument(
        "-e",
        "--exclude-layers",
        nargs="*",
        type=str,
        help="Case insensitive list of layers to exclude.",
        default=[],
    )
    cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
        "pickle", directories=False
    )
    args = parser.parse_args()

    if args.max_per_layer | args.max_absolute | args.print_table:
        inspect_params(
            args.snapshot,
            args.max_per_layer,
            args.max_absolute,
            args.print_table,
            args.exclude_layers,
        )
    if args.plot_accuracies:
        plot_accuracies(args.snapshot)

    if args.print_infos:
        with open(args.snapshot, "rb") as f:
            data: TrainingState = pickle.load(f)
            f.close()
        print("################")
        print(f"base_learning_rate = {data.base_learning_rate}")
        print(f"base_momentum      = {data.base_momentum}")
        print(f"base_weight_decay  = {data.base_weight_decay}")
        print(f"batch_size         = {data.batch_size}")
        print(f"schedule           = {data.schedule}")
        print("################")

    if args.print_accuracies:
        with open(args.snapshot, "rb") as f:
            data: TrainingState = pickle.load(f)

        accuracies_and_losses = get_accuracies_and_losses(data)
        if not accuracies_and_losses:
            print("No accuracies found.")
        else:

            def fmt(x):
                return "nan" if np.isnan(x) else f"{x:.4f}"

            rows = []
            for name, (acc, _) in sorted(accuracies_and_losses.items()):
                max_acc = max((v for v in acc if not np.isnan(v)), default=float("nan"))
                rows.append(
                    [name, fmt(max_acc), "[" + ", ".join(fmt(v) for v in acc) + "]"]
                )

            from tabulate import tabulate

            print(
                tabulate(
                    rows, headers=["Name", "Max acc", "All accs"], tablefmt="simple"
                )
            )

    if args.last_accuracies_are_bigger_than is not None:
        with open(args.snapshot, "rb") as f:
            data: TrainingState = pickle.load(f)
            f.close()
        accuracies_and_losses = get_accuracies_and_losses(data)
        min_accuracy = min([a[0][-1] for a in accuracies_and_losses.values()])
        if min_accuracy >= args.last_accuracies_are_bigger_than:
            print(
                f"All accuracies are above the threshold: {min_accuracy:.2f} >= {args.last_accuracies_are_bigger_than}"
            )
        else:
            print(
                f"Some accuracies are below the threshold: {min_accuracy:.2f} < {args.last_accuracies_are_bigger_than}"
            )
            exit(1)


if __name__ == "__main__":
    main()
