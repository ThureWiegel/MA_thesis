"""Active vs idle power and energy-per-frame from the measurement JSONs.

For each build variant, averaged over all iterations:
  P_idle    mean total power over the idle-baseline window [t_idle_start, t_idle_stop]
  P_active  mean total power over the active window        [t_start, t_stop]
  dP        P_active - P_idle  (differential / compute power, as in the paper)
  E/frame   P_active / mean_fps * 1000  [mJ]               (total energy per frame)
  dE_frame  dP       / mean_fps * 1000  [mJ]               (differential energy per frame)

Total power sums the three FPGA-board rails only; the host server (fpga03) and the
network switch (100G) rails are excluded, consistent with the paper's board-level
differential-energy methodology.

Run:  uv run python idle_active_power.py
"""
import glob
import json
import statistics
from collections import defaultdict

FOLDER = "data/mobilenet_bs256_x10"

# Non-board rails to exclude (host server + network switch).
_NON_BOARD = ("/fpga03/", "/100g/", "/switch/")


def total_power(data, t0, t1):
    tot = 0.0
    for dev, samples in data.items():
        if dev == "stats" or any(x in dev.lower() for x in _NON_BOARD):
            continue
        ps = [
            (s["p"] if "p" in s else s["i"] * 12)
            for s in samples
            if isinstance(s, dict) and "t" in s and t1 >= s["t"] >= t0
        ]
        if ps:
            tot += sum(ps) / len(ps)
    return tot


def main():
    res = defaultdict(lambda: {"idle": [], "active": [], "fps": []})
    for main_json in sorted(glob.glob(f"{FOLDER}/*.json")):
        if main_json.endswith("-stats.json"):
            continue
        stats_json = main_json[:-5] + "-stats.json"
        try:
            data = json.load(open(main_json))
            st = json.load(open(stats_json))
        except (OSError, ValueError):
            continue
        variant = "baseline" if "noenergycost" in main_json else "energy-aware"
        pi = total_power(data, st["t_idle_start"], st["t_idle_stop"])
        pa = total_power(data, st["t_start"], st["t_stop"])
        if pi > 0 and pa > 0:
            res[variant]["idle"].append(pi)
            res[variant]["active"].append(pa)
            res[variant]["fps"].append(st["mean_fps"])

    hdr = (
        f"{'variant':13}{'n':>4}{'P_idle[W]':>11}{'P_active[W]':>12}"
        f"{'dP[W]':>8}{'E/frame[mJ]':>13}{'dE_frame[mJ]':>13}"
    )
    print(hdr)
    print("-" * len(hdr))
    for v in ("baseline", "energy-aware"):
        d = res[v]
        if not d["idle"]:
            continue
        pi = statistics.mean(d["idle"])
        pa = statistics.mean(d["active"])
        fps = statistics.mean(d["fps"])
        dP = pa - pi
        print(
            f"{v:13}{len(d['idle']):>4}{pi:>11.1f}{pa:>12.1f}"
            f"{dP:>8.1f}{pa / fps * 1000:>13.1f}{dP / fps * 1000:>13.1f}"
        )


if __name__ == "__main__":
    main()
