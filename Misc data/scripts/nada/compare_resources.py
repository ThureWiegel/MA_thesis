# PYTHON_ARGCOMPLETE_OK
import argparse
import re
from typing import Any, Callable, cast

import argcomplete
import pandas
from plotnine import aes, geom_abline, geom_boxplot, geom_point, ggplot, theme
from rich.table import Column, Table

import nada.layer
import nada.place as place
import nada.serialize as serialize
from build.collect_results import FitterResources
from build.hardware_session import get_session_info
from nada.console import console
from nada.hardware import M20K, MLAB

parser = argparse.ArgumentParser("Load and deserialize info json for debugging")
info_arg = parser.add_argument("info")
cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
    "json", directories=False
)
args = parser.parse_args()

info = get_session_info(args.info)

ser_cfg = serialize.DefaultSerializerConfig.add(nada.layer.AllSpecsSerializer())

split_graph = ser_cfg.backward(info, place.SplitGraph)
placement = ser_cfg.backward(info["placement"], place.GraphPlacement)
resources: list[FitterResources] = info["fitter_resources"]
resources: list[FitterResources] = info["synthesis_resources"]


def get_actual_resources():
    layer_name_regex = re.compile(r"l\d+_(.*)")
    return {
        placement.graph.layer_ref_by_name(m.group(1)): rs
        for device_resources in resources
        for name, rs in device_resources["children"]["socket"]["children"]["inst"][
            "children"
        ].items()
        if (m := layer_name_regex.fullmatch(name))
    }


def compare_layer_resources():
    actual_resources = get_actual_resources()

    all_ratios = {
        "actual": [],
        "expected": [],
        "type": [],
    }

    def compare_resource(
        name: str,
        expected: Callable[[place.ResourceUsage], int],
        actual: Callable[[FitterResources], int],
        available: list[float],
    ):
        table = Table(
            "layer",
            "device",
            *(
                Column(name, justify="right")
                for name in ("expected", "actual", "difference", "ratio")
            ),
        )

        def add_row(name, device, expected, actual, style=""):
            table.add_row(
                name,
                str(device),
                str(expected),
                str(actual),
                str(expected - actual),
                f"{actual / expected:.3f}"
                if expected != 0
                else "∞"
                if actual != 0
                else "",
                style=style,
            )

        expected_values = {
            lr: expected(placement.layer_placements[lr.index].resource)
            for lr in placement.graph.layer_refs()
        }
        actual_values = {
            lr: actual(actual_resources[lr]) for lr in placement.graph.layer_refs()
        }

        for lr in placement.graph.layer_refs():
            add_row(
                placement.graph[lr].name,
                placement.layer_placements[lr.index].device,
                expected_values[lr],
                actual_values[lr],
            )

        for device, _ in enumerate(placement.cluster.devices):
            device_layers = [
                lr
                for lr in placement.graph.layer_refs()
                if placement.layer_placements[lr.index].device == device
            ]
            expected_total = sum(expected_values[lr] for lr in device_layers)
            actual_total = sum(actual_values[lr] for lr in device_layers)
            add_row(
                "sum",
                device,
                expected_total,
                actual_total,
                style="bold",
            )

        add_row(
            "sum",
            "all",
            sum(expected_values.values()),
            sum(actual_values.values()),
            style="bold",
        )

        # scale = 1 / max(expected_values[lr] for lr in placement.graph.layer_refs())
        scale = 1 / max(available)
        all_ratios["actual"] += [
            scale * actual_values[lr] for lr in placement.graph.layer_refs()
        ]
        all_ratios["expected"] += [
            scale * expected_values[lr] for lr in placement.graph.layer_refs()
        ]
        all_ratios["type"] += [name for lr in placement.graph.layer_refs()]

        print()
        print(f"{name}:")
        console.print(table)

    compare_resource(
        "DSPs",
        lambda r: r.dsp,
        lambda r: r["dsps"],
        [d.dsps for d in placement.cluster.devices],
    )
    compare_resource(
        "M20Ks",
        lambda r: r.mems.get(M20K, 0),
        lambda r: r["memBlocks"],
        [d.mems[M20K] for d in placement.cluster.devices],
    )
    compare_resource(
        "MLABs",
        lambda r: r.mems.get(MLAB, 0),
        lambda r: int(r["memAlms"]) // 10,
        [d.mems[MLAB] for d in placement.cluster.devices],
    )
    compare_resource(
        "Regs",
        lambda r: r.regs,
        lambda r: r["regs"],
        [d.regs for d in placement.cluster.devices],
    )

    (
        ggplot(
            pandas.DataFrame(all_ratios),
            aes(x="expected", y="actual", color="type"),
        )
        + geom_point()
        + theme(figure_size=(10, 10))
        + geom_abline(alpha=0.1)
    ).show()
    (
        ggplot(
            pandas.DataFrame(all_ratios),
            aes(x="type", y="actual - expected", color="type"),
        )
        + geom_boxplot(coef=100)
        + theme(figure_size=(10, 10))
    ).show()


compare_layer_resources()
