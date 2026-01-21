# PYTHON_ARGCOMPLETE_OK
import argparse
import pickle
import re
from functools import reduce
from pathlib import Path
from typing import Any, Callable, cast

import argcomplete
from rich.table import Column, Table

import nada.layer
import nada.place as place
import nada.serialize as serialize
from build.collect_results import FitterResources
from build.hardware_session import get_session_info
from nada.console import console
from nada.hardware import M20K, MLAB
from nada.utils import dict_add

parser = argparse.ArgumentParser("Load and deserialize info json for debugging")
info_arg = parser.add_argument("info", nargs="?")
cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
    "json", directories=False
)
parser.add_argument("-s", "--snapshot", type=Path)
args = parser.parse_args()

info = get_session_info(args.info)

ser_cfg = serialize.DefaultSerializerConfig.add(nada.layer.AllSpecsSerializer())

split_graph = ser_cfg.backward(info, place.SplitGraph)
placement = ser_cfg.backward(info["placement"], place.GraphPlacement)
if "fitter_resources" in info:
    resources: list[FitterResources] = info["fitter_resources"]


def list_tiles_for_layer(name):
    for ty, n in reduce(
        dict_add,
        [
            m.n_mems
            for m in cast(Any, placement).mem_mappings[
                placement.graph.layer_ref_by_name(name).index
            ]
        ],
    ).items():
        print(f"{ty.name}: {n}")
        print("--------")

    for m in cast(Any, placement).mem_mappings[
        placement.graph.layer_ref_by_name(name).index
    ]:
        print(f"{m.shape.depth} x {m.shape.width}")
        for t in m.tiles:
            print(f"    {t.depth} x {t.width} #{t.n_mems} of {t.kind.name}")


def load_snapshot(path):
    global state
    with open(path, "rb") as f:
        state = pickle.load(f)


if args.snapshot is not None:
    load_snapshot(args.snapshot)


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

    def compare_resource(
        expected: Callable[[place.ResourceUsage], int],
        actual: Callable[[FitterResources], int],
    ):
        table = Table(
            "layer",
            "device",
            *(
                Column(name, justify="right")
                for name in ("expected", "actual", "difference")
            ),
        )

        expected_values = {
            lr: expected(placement.layer_placements[lr.index].resource)
            for lr in placement.graph.layer_refs()
        }
        actual_values = {
            lr: actual(actual_resources[lr]) for lr in placement.graph.layer_refs()
        }

        for lr in placement.graph.layer_refs():
            table.add_row(
                placement.graph[lr].name,
                str(placement.layer_placements[lr.index].device),
                str(expected_values[lr]),
                str(actual_values[lr]),
                str(expected_values[lr] - actual_values[lr]),
            )

        for device, _ in enumerate(placement.cluster.devices):
            device_layers = [
                lr
                for lr in placement.graph.layer_refs()
                if placement.layer_placements[lr.index].device == device
            ]
            expected_total = sum(expected_values[lr] for lr in device_layers)
            actual_total = sum(actual_values[lr] for lr in device_layers)
            table.add_row(
                "total",
                str(device),
                str(expected_total),
                str(actual_total),
                str(expected_total - actual_total),
                style="bold",
            )

        table.add_row(
            "total",
            "all",
            str(sum(expected_values.values())),
            str(sum(actual_values.values())),
            str(sum(expected_values.values()) - sum(actual_values.values())),
            style="bold",
        )

        console.print(table)

    print()
    print("DSPs:")
    compare_resource(lambda r: r.dsp, lambda r: r["dsps"])

    print()
    print("M20Ks:")
    compare_resource(lambda r: r.mems.get(M20K, 0), lambda r: r["memBlocks"])

    print()
    print("MLABs:")
    compare_resource(lambda r: r.mems.get(MLAB, 0), lambda r: int(r["memAlms"]) // 10)

    def list_resource(actual: Callable[[FitterResources], int]):
        table = Table("layer", "device", Column("actual", justify="right"))
        sorted_resources = [(lr, actual(r)) for lr, r in actual_resources.items()]
        sorted_resources.sort(key=lambda r: -r[1])

        visited_devices = set()
        for lr, value in sorted_resources:
            device = placement.layer_placements[lr.index].device
            table.add_row(
                placement.graph[lr].name,
                str(device),
                str(value),
                style="" if device in visited_devices else "bold",
            )
            visited_devices.add(device)

        for device, _ in enumerate(placement.cluster.devices):
            table.add_row(
                "total",
                str(device),
                str(
                    sum(
                        value
                        for lr, value in sorted_resources
                        if placement.layer_placements[lr.index].device == device
                    )
                ),
                style="bold",
            )

        console.print(table)

    print()
    print("Regs:")
    compare_resource(lambda r: r.regs, lambda r: r["regs"])

    print()
    print("ALMs:")
    list_resource(lambda r: int(r["almsNeeded"]))


def print_table(
    data: list[dict[str, Any]] | dict[str, dict[str, Any]],
    *,
    sort: Callable[[dict[str, Any]], Any] | str | None = None,
):
    if isinstance(data, dict):
        return print_table(
            [{"key": key, **value} for key, value in data.items()], sort=sort
        )

    if isinstance(sort, str):
        _prev = sort
        sort = lambda row: row.get(_prev)
    if sort is not None:
        data.sort(key=sort)

    keys = list(set(key for row in data for key in row.keys()))
    keys.sort()

    def to_table_entry(value: Any):
        return str(value)[:20]

    table = Table(*keys)
    for row in data:
        table.add_row(*(to_table_entry(row.get(key, "")) for key in keys))

    console.print(table)


def monitor_total(resources):
    return sum(
        (v["regs"] if "monitorEntityInstance" in k else monitor_total(v["children"]))
        for k, v in resources.items()
    )
