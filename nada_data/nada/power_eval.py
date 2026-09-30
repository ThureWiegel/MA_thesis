"""Analyse FPGA power-measurement runs.

A measurement run produces a pair of files per ``(iteration, batch size)`` in the
results folder:

* ``<i>-bs-<bs>-log-<BUILD_NAME>.json`` -- raw MQTT samples per device/rail:
  ``{"devices/<mnemonic>/data/<rail>": [{"i"|"p", "joules", "t"}, ...],
     "stats": {"topics": [...]}}``
* ``<i>-bs-<bs>-log-<BUILD_NAME>-stats.json`` -- run metadata: ``t_start``,
  ``t_stop``, ``mean_fps``, ``target_fps``, ``batch_size``, ``num_ports``,
  ``configuration`` (the ``CIResources`` used), optional ``control_times`` and
  ``build_name``.

This module turns a folder of those pairs into per-build / per-group power and
throughput statistics, two plots (a device-grid heatmap and mJ-per-frame over
batch size), and JSON summaries. Device counts come from ``configuration`` (not
the filename); the model/variant name is the single build-name segment in front
of the ``-agilex_…`` device suffix, so no model names are hard-coded.

The public entry point is :func:`run`; ``scripts/evaluate_power_variance.py`` is a
thin CLI around it.
"""

import glob
import json
import os
import re
from pathlib import Path
from typing import cast

import numpy as np
import pandas as pd
import seaborn as sns
from epg import CIResources
from matplotlib import pyplot as plt
from plotnine import (
    aes,
    element_blank,
    facet_wrap,
    geom_text,
    geom_tile,
    ggplot,
    labs,
    scale_color_identity,
    scale_fill_gradientn,
    scale_x_continuous,
    scale_y_continuous,
    theme,
    theme_bw,
)

from nada.hardware import device_name_alternation

# Device names/families (agilex, arria, …) come from nada.hardware. ``DEVICE_NAMES``
# anchors the start of the device suffix; ``DEVICE_TOKEN`` matches a full device-count
# token such as ``agilex_ia_840fx4``, ``arria10gx1150x1`` or ``arria10gx1150_slowx2``.
DEVICE_NAMES = device_name_alternation()
DEVICE_TOKEN = rf"(?:{DEVICE_NAMES})\w*x\d+"

# Infrastructure devices reported alongside the FPGAs.
SERVER_MNEMONIC = "fpga03"  # host server
SWITCH_MNEMONIC = "100G"  # network switch
# One FPGA in the pool is flaky; its reading is replaced by the mean of the
# other (identical) FPGAs in the same run. See :func:`average_flaky_device`.
FLAKY_DEVICE = "glum race"

# --- FPS estimation model -------------------------------------------------
# Calibrated against the build
#   eval-clusters-startfrom3k8-regs0.45-mobilenetv2-agilex_ia_840fx3_agilex_intel_devx3-hollowed-2025-07-23-09-46-16
# Per-device control overheads were profiled with viztracer, which itself slows
# the host down, so they are scaled back up by VIZTRACER_SPEED_FACTOR. Per-device
# times are stored as the measured 6-device totals divided by 6.
VIZTRACER_MEAN_FPS = 2055.4
EXPECTED_MEAN_FPS = 2067.2
VIZTRACER_SPEED_FACTOR = EXPECTED_MEAN_FPS / VIZTRACER_MEAN_FPS

PIPELINE_LATENCY_FRAMES = 20
# Fixed parameter-update cost: 320 weight rows * 1280 cols streamed at 200 MHz.
PARAMETER_UPDATE_TIME = 320 * 1280 / 200e6

# Per-device control phase durations (seconds), measured as a 6-device total / 6.
START_TIME = 2.3e-6 / 6
WAIT_BATCH_DONE_TIME = 1.2e-3 / 6
PARAMS_UPDATE_START_TIME = 1.9e-3 / 6
PARAMS_UPDATE_DONE_GATHER_TIME = 1.8e-3 / 6

# Heatmap excludes device-count combinations that were only partially measured.
HEATMAP_EXCLUDED_COMBOS = [(1, 2), (1, 3), (2, 1)]  # (agilex_ia_840f, agilex_intel_dev)

# Facet order for the heatmap: left->right, top->bottom.
VARIANT_ORDER = [
    "Baseline",
    "Activation Recomputation",
    "Multipumping",
    "Activation Recomputation / Multipumping",
]


# ---------------------------------------------------------------------------
# Metadata (sourced from the stats configuration + build name)
# ---------------------------------------------------------------------------


def device_counts(config: CIResources) -> tuple[int, int]:
    """(# agilex_ia_840f, # agilex_intel_dev) from the measured configuration."""
    types = [fpga["type"] for fpga in config["fpgas"]]
    return types.count("agilex_ia_840f"), types.count("agilex_intel_dev")


def build_name_from_stem(stem: str) -> str:
    """Build name from a log file stem (drops the ``<i>-bs-<bs>-log-`` prefix)."""
    return re.sub(r"^\d+-bs-\d+-log-", "", stem)


def parse_run_idx(stem: str) -> int | None:
    m = re.match(r"^(\d+)", stem)
    return int(m.group(1)) if m else None


def parse_net_type(name: str) -> str | None:
    """Model+variant identifier for a run.

    Newer runs name the log directly after the build, with device counts carried
    in the stats configuration instead of the filename, e.g.
    ``0-bs-256-log-mobilenetv2_cache_optimized`` -> ``mobilenetv2_cache_optimized``.
    Older runs embed the build inside an ``…-<net_type>-agilex_…x<N>_…-<date>``
    name; there the model+variant is the single dash-delimited segment directly
    before the ``-agilex_…`` device suffix (the model and its variant tags are
    underscore-joined into that one segment), e.g.
    ``…-mnasnet1_0_cache_optimized-agilex_ia_840fx3_…`` -> ``mnasnet1_0_cache_optimized``.
    """
    build = build_name_from_stem(name)
    m = re.search(rf"(?:^|-)([^-]+)-(?:{DEVICE_NAMES})", build)
    return m.group(1) if m else (build or None)


def parse_device_tag(name: str) -> str:
    """Optional build-variant tag carried in the device suffix (usually empty)."""
    ia = re.search(r"agilex_ia_840f(?:_(?P<tag>[a-z]+))?x\d+", name)
    dev = re.search(r"agilex_intel_dev(?:_(?P<tag>[a-z]+))?x\d+", name)
    tags = sorted(
        {m.group("tag") for m in (ia, dev) if m is not None and m.group("tag")}
    )
    return "_".join(tags)


def parse_build_variant(name: str) -> str:
    """Free-text build variant: the suffix after the ``-<device>x<N>`` device part.

    Distinguishes builds of the *same* network and cluster, e.g.
    ``…_cache_optimized-agilex_ia_840fx4-new-cost-only-64groups`` -> ``new-cost-only-64groups``
    vs ``…-agilex_ia_840fx4-max25percentup`` -> ``max25percentup``. The trailing
    portion is kept verbatim, so a build timestamp (``…-840fx4-2026-05-10-09-54-50``
    -> ``2026-05-10-09-54-50``) serves as the distinguisher too. Runs with no suffix
    (e.g. the short ``…-log-mobilenetv2_cache_optimized`` name) yield ``""``.
    """
    build = build_name_from_stem(name)
    m = re.search(rf"{DEVICE_TOKEN}-(.*)", build)
    return m.group(1) if m else ""


def cache_tag(net_type: str) -> str:
    """``multipumping`` (without ``_no(t)_cache_optimized``) implies cache optimized."""
    if "_not_cache_optimized" in net_type or "_no_cache_optimized" in net_type:
        return ""
    if "_cache_optimized" in net_type or "_multipumping" in net_type:
        return "Activation Recomputation"
    return ""


def mp_tag(net_type: str) -> str:
    return "Multipumping" if "_multipumping" in net_type else ""


# Abbreviations for the compact "tags" column; TAG_LEGEND is printed above the tables.
TAG_ABBREVIATIONS = {
    "Activation Recomputation": "AC",
    "Multipumping": "MP",
}
TAG_LEGEND = "Tags: " + ", ".join(f"{v} = {k}" for k, v in TAG_ABBREVIATIONS.items())


def build_tags(net_type: str) -> str:
    """Compact build tags, e.g. ``"AC"``, ``"MP"`` or ``"AC, MP"`` ("" for a baseline)."""
    tags = (cache_tag(net_type), mp_tag(net_type))
    return ", ".join(TAG_ABBREVIATIONS[t] for t in tags if t)


# ---------------------------------------------------------------------------
# Loading + per-device power
# ---------------------------------------------------------------------------


def _device_rows(
    main_json_path: str, stats_json_path: str, no_switch: bool
) -> list[dict]:
    """Per-device mean-power rows for one measurement file pair."""
    with open(main_json_path) as f:
        data_dict = json.load(f)
    stats = data_dict.get("stats", {})
    if stats.get("topics") is not None:
        with open(stats_json_path) as f:
            stats = {**stats, **json.load(f)}
    config = cast(CIResources, stats["configuration"])

    t_start, t_stop = stats["t_start"], stats["t_stop"]
    stem = Path(main_json_path).stem
    build_name = build_name_from_stem(stem)
    net_type = parse_net_type(stem)
    n840f, ndev = device_counts(config)
    dev_tag = parse_device_tag(stem)
    build_variant = parse_build_variant(stem)
    control_times = stats.get("control_times") or {}

    rows = []
    for device, samples in data_dict.items():
        if device == "stats":
            continue
        m = re.match(r"^devices/(.*?)/data", device)
        if m:
            mnemonic = m.group(1)
            rtl_idx = next(
                (
                    i
                    for i, fpga in enumerate(config["fpgas"])
                    if fpga["mnemonic"] == mnemonic
                ),
                None,
            )
        else:
            # e.g. "devices/100G/data/230V" or "devices/fpga03/data/230V"
            m2 = re.match(r"^devices/([^/]+)/", device)
            mnemonic = m2.group(1) if m2 else device
            rtl_idx = None

        powers = [
            s["p"] if "p" in s else s["i"] * 12
            for s in samples
            if t_stop >= s["t"] >= t_start
        ]
        power = float(np.mean(powers))
        if device == f"devices/{SWITCH_MNEMONIC}/data/230V":
            power = 0.0 if no_switch else power * stats["num_ports"] / 64

        rows.append(
            {
                "model_name": stem,
                "build_name": build_name,
                "mnemonic": mnemonic,
                "rtl_idx": rtl_idx,
                "power": power,
                "mean_fps": stats["mean_fps"],
                "target_fps": stats["target_fps"],
                "total_time": t_stop - t_start,
                "batch_size": stats["batch_size"],
                "run_idx": parse_run_idx(stem),
                "net_type": net_type,
                "agilex_ia_840f": n840f,
                "agilex_intel_dev": ndev,
                "device_tag": dev_tag,
                "build_variant": build_variant,
                "min_samples": len(powers),
                **{
                    f"control_times_{k}": v
                    for k, v in control_times.items()
                    if not k.endswith("_std")
                },
            }
        )
    return rows


def rebuild_command(main_json_path: str) -> str | None:
    """`nada build` command for a run that is missing its ``-stats.json``."""
    m = re.search(
        r"clusters-[^/]*-([^-]+)-([^-]+(?:-[^-]+)*)-\d{4}-\d{2}-\d{2}-\d{2}-\d{2}-\d{2}\.json",
        main_json_path,
    )
    if not m:
        return None
    model_name, suffix = m.group(1), m.group(2)
    ia = re.search(r"agilex_ia_840f(?:_[a-z]+)?x(\d+)", suffix)
    dev = re.search(r"agilex_intel_dev(?:_[a-z]+)?x(\d+)", suffix)
    ia_count = ia.group(1) if ia else "0"
    dev_count = dev.group(1) if dev else "0"
    return (
        f"nada build {model_name} {ia_count} agilex_ia_840f "
        f"{dev_count} agilex_intel_dev -m --now"
    )


def load_samples(folder: str, no_switch: bool) -> tuple[pd.DataFrame, set[str]]:
    """Load every measurement pair in ``folder`` into a per-device DataFrame.

    Returns the DataFrame and the set of rebuild commands for runs whose
    ``-stats.json`` is missing.
    """
    # Only measurement logs (``<i>-bs-<bs>-log-<build>.json``); this skips the
    # module's own JSON outputs (mean_fps_per_build, mjpf_over_bs) on a rerun.
    json_files = [
        f
        for f in glob.glob(os.path.join(folder, "*.json"))
        if "-stats" not in f and "-log-" in os.path.basename(f)
    ]
    rows: list[dict] = []
    broken_builds: set[str] = set()
    for main_json in json_files:
        stats_json = main_json.replace(".json", "-stats.json")
        if os.path.exists(stats_json):
            rows.extend(_device_rows(main_json, stats_json, no_switch))
        else:
            cmd = rebuild_command(main_json)
            if cmd:
                broken_builds.add(cmd)
            print(f"rm {main_json}")
    return pd.DataFrame(rows), broken_builds


# ---------------------------------------------------------------------------
# Aggregation
# ---------------------------------------------------------------------------

GROUP_COLS = [
    "net_type",
    "agilex_ia_840f",
    "agilex_intel_dev",
    "device_tag",
    "build_variant",
    "run_idx",
    "target_fps",
    "total_time",
    "model_name",
    "build_name",
    "batch_size",
]


def average_flaky_device(
    df: pd.DataFrame, mnemonic: str = FLAKY_DEVICE, value_col: str = "power"
) -> pd.DataFrame:
    """Replace the flaky device's power with the mean of its sibling FPGAs.

    For each row of the flaky device, average ``value_col`` over the other FPGAs
    in the same run (same net_type, device counts, tag and rtl position) and
    relabel it ``"averaged device"``.
    """
    df = df.copy()
    for idx, row in df.iterrows():
        if row["mnemonic"] != mnemonic:
            continue
        mask = (
            (df["net_type"] == row["net_type"])
            & (df["agilex_ia_840f"] == row["agilex_ia_840f"])
            & (df["agilex_intel_dev"] == row["agilex_intel_dev"])
            & (df["device_tag"] == row["device_tag"])
            & (df["rtl_idx"] == row["rtl_idx"])
            & (df["mnemonic"] != mnemonic)
        )
        others = cast("pd.Series", df.loc[mask, value_col])
        if len(others) > 0:
            df.at[idx, value_col] = others.mean()
            df.at[idx, "mnemonic"] = "averaged device"
    return df


def aggregate_groups(df: pd.DataFrame) -> pd.DataFrame:
    """Per-run totals, splitting power into server / switch / FPGA contributions."""
    df = df.copy()
    df["millijoules_per_frame"] = 1000 * df["power"] / df["mean_fps"]

    server_mask = df["mnemonic"] == SERVER_MNEMONIC
    switch_mask = df["mnemonic"] == SWITCH_MNEMONIC
    infra_mask = df["mnemonic"].isin([SERVER_MNEMONIC, SWITCH_MNEMONIC])

    def aggregate(sub_df: pd.DataFrame, suffix: str | None = None) -> pd.DataFrame:
        agg = {"power": "sum", "millijoules_per_frame": "sum"}
        if not suffix:
            agg |= {
                "mean_fps": "mean",
                "min_samples": "min",
                "mnemonic": lambda x: ",".join(sorted(set(x))),
            }
            control_cols = [c for c in sub_df.columns if c.startswith("control_times_")]
            agg.update({c: "mean" for c in control_cols})
        result = sub_df.groupby(GROUP_COLS, as_index=False).agg(agg)
        if suffix:
            result = result.rename(
                columns={
                    c: f"{c}_{suffix}"
                    for c in ("power", "millijoules_per_frame")
                    if c in result.columns
                }
            )
        return result

    final = aggregate(df)
    for sub_df, suffix in (
        (df[server_mask], "server"),
        (df[switch_mask], "switch"),
        (df[~infra_mask], "fpgas"),
    ):
        final = pd.merge(final, aggregate(sub_df, suffix), on=GROUP_COLS, how="outer")
    return final


def estimate_fps(mean_df: pd.DataFrame) -> pd.DataFrame:
    """Add ``estimated_fps`` / ``fps_difference`` from the control-overhead model."""
    mean_df = mean_df.copy()
    device_factor = mean_df["agilex_intel_dev"] + mean_df["agilex_ia_840f"]
    batch_size = 256

    control_time = (
        VIZTRACER_SPEED_FACTOR
        * (START_TIME + WAIT_BATCH_DONE_TIME + PARAMS_UPDATE_START_TIME)
        * device_factor
    )
    parameter_update_time = (
        VIZTRACER_SPEED_FACTOR * PARAMS_UPDATE_DONE_GATHER_TIME * device_factor
    ) + PARAMETER_UPDATE_TIME

    time_per_batch = (
        (batch_size + PIPELINE_LATENCY_FRAMES) / mean_df["target_fps"]
        + parameter_update_time
        + control_time
    )
    mean_df["estimated_fps"] = batch_size / time_per_batch
    mean_df["fps_difference"] = mean_df["mean_fps"] - mean_df["estimated_fps"]
    return mean_df


# ---------------------------------------------------------------------------
# Tables
# ---------------------------------------------------------------------------


def snake_to_acronym(s: str) -> str:
    return "".join(word[0].upper() for word in s.split("_"))


def calc_stats(group: pd.DataFrame, name: str) -> dict:
    mean = group[name].mean()
    std = group[name].std()
    return {
        f"{snake_to_acronym(name)}\n mean": f"{mean:.1f}",
        f"{snake_to_acronym(name)}\n %": f"{100 * std / mean:.2f} %",
    }


def _build_label(group: pd.DataFrame, whole_build_name: bool) -> dict:
    """Identifying columns for a table row: one whole-build-name column, or the
    split model_name / build_variant pair."""
    first = group.iloc[0]
    if whole_build_name:
        return {"build_name": first["build_name"]}
    return {"model_name": first["net_type"], "build_variant": first["build_variant"]}


def fps_table(mean_df: pd.DataFrame, whole_build_name: bool = False) -> pd.DataFrame:
    rows = []
    group_keys = (
        ["build_name", "batch_size"]
        if whole_build_name
        else ["net_type", "batch_size", "device_tag", "build_variant"]
    )
    for _keys, group in mean_df.groupby(group_keys):
        rows.append(
            {
                **_build_label(group, whole_build_name),
                **calc_stats(group, "mean_fps"),
                **calc_stats(group, "estimated_fps"),
                **calc_stats(group, "fps_difference"),
                "min_fps_difference": group["fps_difference"].min(),
                "max_fps_difference": group["fps_difference"].max(),
            }
        )
    return pd.DataFrame(rows)


def power_table(grouped, whole_build_name: bool = False) -> pd.DataFrame:
    rows = []
    for _keys, group in grouped:
        first = group.iloc[0]
        net_type = first["net_type"]
        ia, dev, bs = (
            first["agilex_ia_840f"],
            first["agilex_intel_dev"],
            first["batch_size"],
        )
        rows.append(
            {
                **_build_label(group, whole_build_name),
                "tags": build_tags(net_type),
                "840fx\ndevx": f"{ia} : {dev}",
                "bs": f"{bs}",
                "mjpf\n fpga+switch": f"{group['millijoules_per_frame_fpgas'].mean() + group['millijoules_per_frame_switch'].mean()}",
                **calc_stats(group, "millijoules_per_frame"),
                "MJPF\ndiff": f"{group['millijoules_diff'].mean():.2f}",
                **calc_stats(group, "mean_fps"),
                **calc_stats(group, "estimated_fps"),
                **calc_stats(group, "fps_difference"),
                **calc_stats(group, "target_fps"),
                "% target\nfps": f"{group['percent_of_target_fps'].mean():.0f}",
                "#": f"{len(group['power'])}",
                "min / max / #\nsamples": f"{group['min_samples'].min()} / {group['min_samples'].max()} / {len(group['min_samples'])}",
                **{
                    snake_to_acronym(c): f"{group[c].mean() * 1000:.2f}ms"
                    for c in group.columns
                    if c.startswith("control_times_")
                },
            }
        )
    return pd.DataFrame(rows)


# ---------------------------------------------------------------------------
# Plots
# ---------------------------------------------------------------------------


def _variant_label(row) -> str:
    parts = [row["cache_tag"], row["mp_tag"], row["device_tag"], row["build_variant"]]
    parts = [p for p in parts if p]
    return " / ".join(parts) if parts else "Baseline"


def plot_heatmap(mean_df: pd.DataFrame, out_path: Path) -> bool:
    """mJ/frame over the device-count grid, faceted by build variant. False if empty."""
    excluded = " and ".join(
        f"not (agilex_ia_840f == {ia} and agilex_intel_dev == {dev})"
        for ia, dev in HEATMAP_EXCLUDED_COMBOS
    )
    grouped_df = (
        mean_df.query(f"agilex_ia_840f > 0 and {excluded}")
        .groupby(
            [
                "agilex_ia_840f",
                "agilex_intel_dev",
                "net_type",
                "device_tag",
                "build_variant",
            ],
            as_index=False,
        )
        .agg(
            {
                "millijoules_per_frame": "mean",
                "percent_of_target_fps": "mean",
                "mean_fps": "mean",
                "target_fps": "mean",
            }
        )
    )
    if grouped_df.empty:
        return False

    grouped_df["cache_tag"] = grouped_df["net_type"].apply(cache_tag)
    grouped_df["mp_tag"] = grouped_df["net_type"].apply(mp_tag)
    labels = grouped_df.apply(_variant_label, axis=1)
    # Keep the known variants in their canonical order, then append any free-text
    # build variants so they get their own facet instead of being dropped to NaN.
    categories = VARIANT_ORDER + sorted(set(labels) - set(VARIANT_ORDER))
    grouped_df["variant"] = pd.Categorical(labels, categories=categories, ordered=True)

    threshold = grouped_df["millijoules_per_frame"].mean()
    grouped_df["text_color"] = grouped_df["millijoules_per_frame"].apply(
        lambda x: "white" if x > threshold else "black"
    )
    grouped_df["tile_label_1"] = (
        grouped_df["millijoules_per_frame"].round(0).astype(int).astype(str)
    )
    grouped_df["tile_label_2"] = grouped_df["mean_fps"].round(1).astype(str) + " fps"

    rocket_r = sns.color_palette("rocket_r", as_cmap=True)
    colors = [rocket_r(i) for i in range(rocket_r.N)]

    def axis_breaks(col: str) -> list[int]:
        return list(range(int(grouped_df[col].min()), int(grouped_df[col].max()) + 1))

    p = (
        ggplot(
            grouped_df,
            aes(x="agilex_ia_840f", y="agilex_intel_dev", fill="millijoules_per_frame"),
        )
        + geom_tile()
        + geom_text(
            aes(label="tile_label_1", color="text_color"), show_legend=False, size=10
        )
        + geom_text(
            aes(label="tile_label_2", color="text_color"),
            show_legend=False,
            nudge_y=-0.18,
            size=6,
        )
        + scale_fill_gradientn(colors=colors)  # type: ignore
        + scale_color_identity()
        + scale_x_continuous(breaks=axis_breaks("agilex_ia_840f"))
        + scale_y_continuous(breaks=axis_breaks("agilex_intel_dev"))
        + facet_wrap("~variant", ncol=2)
        + labs(x="# BittWare", y="# Dev Kit", fill="mJ/Frame")
        + theme_bw()
        + theme(panel_grid_major=element_blank(), panel_grid_minor=element_blank())
    )
    p.save(out_path, width=8, height=8, bbox_inches="tight")
    return True


def plot_mjpf_over_bs(
    mean_df: pd.DataFrame, out_pdf: Path, out_json: Path, no_switch: bool
) -> None:
    """mJ/frame, fps and watts (server/switch/fpgas) over batch size."""
    mjpf_cols = [c for c in mean_df.columns if c.startswith("millijoules_per_frame")]
    filtered_df = (
        mean_df.groupby(["batch_size"])[[*mjpf_cols, "mean_fps"]].mean().reset_index()
    )

    fig, (ax0, ax1) = plt.subplots(2, 1, sharex=True, figsize=(8, 3.5))

    # Lower subplot: mJ/frame (left axis) and fps (right axis).
    color_mjpf = "tab:red"
    ax1.set_xlabel("Batch Size")
    ax1.set_ylabel("mJ/Frame", color=color_mjpf)
    ax1.semilogx(
        filtered_df["batch_size"],
        filtered_df["millijoules_per_frame"],
        marker="*",
        color=color_mjpf,
        label="mJ/Frame",
    )
    ax1.tick_params(axis="y", labelcolor=color_mjpf)

    ax2 = ax1.twinx()
    color_fps = "tab:green"
    ax2.set_ylabel("fps", color=color_fps)
    ax2.semilogx(
        filtered_df["batch_size"],
        filtered_df["mean_fps"],
        marker="*",
        color=color_fps,
        label="fps",
    )
    ax2.tick_params(axis="y", labelcolor=color_fps)

    lines1, labels1 = ax1.get_legend_handles_labels()
    lines2, labels2 = ax2.get_legend_handles_labels()
    ax1.legend(lines1 + lines2, labels1 + labels2)

    # Upper subplot: watts, split by contribution.
    fps = filtered_df["mean_fps"]
    filtered_df["watts_server"] = (
        fps * filtered_df["millijoules_per_frame_server"] / 1000
    )
    filtered_df["watts_switch"] = (
        fps * filtered_df["millijoules_per_frame_switch"] / 1000
    )
    filtered_df["watts_infrastructure"] = (
        filtered_df["watts_switch"] + filtered_df["watts_server"]
    )
    filtered_df["watts_fpgas"] = fps * filtered_df["millijoules_per_frame_fpgas"] / 1000
    filtered_df["watts"] = fps * filtered_df["millijoules_per_frame"] / 1000

    ax0.semilogx(
        filtered_df["batch_size"],
        filtered_df["watts_server"],
        marker="*",
        label="server",
    )
    if not no_switch:
        ax0.semilogx(
            filtered_df["batch_size"],
            filtered_df["watts_switch"],
            marker="*",
            label="switch",
        )
    ax0.semilogx(
        filtered_df["batch_size"], filtered_df["watts_fpgas"], marker="*", label="fpgas"
    )
    ax0.set_ylabel("watt")
    ax0.tick_params(axis="y")
    ax0.legend()

    xticks = [2**i for i in range(5, 12)]
    xtick_labels = [str(val) for val in xticks]
    ax0.set_xlim(min(xticks), max(xticks))
    for ax in (ax0, ax1):
        ax.set_xticks(xticks)
        ax.set_xticklabels(xtick_labels)
        ax.grid()
    fig.tight_layout()

    fig.savefig(out_pdf)
    filtered_df.to_json(out_json, orient="records", indent=2)


# ---------------------------------------------------------------------------
# Orchestration
# ---------------------------------------------------------------------------


def _suffix(no_switch: bool) -> str:
    return "_no_switch" if no_switch else ""


def run(folder: str, no_switch: bool = False, whole_build_name: bool = False) -> None:
    if no_switch:
        print("No switch measurement")

    out_dir = Path(folder)
    df, broken_builds = load_samples(folder, no_switch)
    print("-------------------------------")
    print(TAG_LEGEND)

    if df.empty:
        print(
            "No valid data found. Ensure *-stats.json files exist alongside the "
            "main JSON files."
        )
        if broken_builds:
            print("\n\n### Broken Builds ###")
            print("\n".join(sorted(broken_builds)))
        return

    # mean_df averages out the flaky device; keep its with-flaky mJ/frame alongside.
    mean_df_flaky = aggregate_groups(df).rename(
        columns={"millijoules_per_frame": "millijoules_per_frame_with_glum_race"}
    )
    mean_df = aggregate_groups(average_flaky_device(df))
    mean_df = mean_df.join(mean_df_flaky["millijoules_per_frame_with_glum_race"])
    mean_df["millijoules_diff"] = (
        mean_df["millijoules_per_frame"]
        - mean_df["millijoules_per_frame_with_glum_race"]
    )
    mean_df["percent_of_target_fps"] = mean_df["mean_fps"] / mean_df["target_fps"] * 100
    mean_df = estimate_fps(mean_df)

    df_fps = fps_table(mean_df, whole_build_name)
    if not df_fps.empty:
        print("\n\n### Mean FPS vs Estimated FPS ###")
        print(df_fps.to_markdown(index=False))
        mean_df.to_json(out_dir / "mean_fps_per_build.json", orient="records", indent=2)
    else:
        print("No mean FPS =(")

    grouped = mean_df.groupby(
        ["build_name", "batch_size"]
        if whole_build_name
        else [
            "net_type",
            "agilex_ia_840f",
            "agilex_intel_dev",
            "device_tag",
            "batch_size",
            "build_variant",
        ]
    )
    control_cols = [c for c in mean_df.columns if c.startswith("control_times_")]
    if control_cols:
        per_group = grouped[control_cols].mean()  # per-group means, one column each
        print(
            {
                c: f"{per_group[c].mean() * 1000:.2f}ms ± "
                f"{per_group[c].std() * 1000:.2f}ms"
                for c in control_cols
            }
        )
    else:
        print({})

    df_power = power_table(grouped, whole_build_name)
    if not df_power.empty:
        print("\n\n### Mean Power and FPS per Group ###")
        print(df_power.to_markdown(index=False))
    else:
        print("No Mean Power =(")

    if broken_builds:
        print("\n\n### Broken Builds ###")
        print("\n".join(sorted(broken_builds)))

    if not plot_heatmap(mean_df, out_dir / f"heatmap{_suffix(no_switch)}.pdf"):
        print("No data for heatmap after filtering.")

    # mJ/frame over batch size uses the flaky-averaged data.
    mean_over_bs = aggregate_groups(average_flaky_device(df))
    plot_mjpf_over_bs(
        mean_over_bs,
        out_dir / f"mjpf_over_bs{_suffix(no_switch)}.pdf",
        out_dir / f"mjpf_over_bs{_suffix(no_switch)}.json",
        no_switch,
    )
