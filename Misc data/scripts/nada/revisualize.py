from __future__ import annotations

import argparse
import json
from pathlib import Path

import nada.place as place
from nada import serialize
from nada.layer import AllSpecsSerializer
from nada.visualize import plot_stats


def load_graph_placement(json_path: Path) -> place.GraphPlacement:
    ser_cfg = serialize.DefaultSerializerConfig.add(AllSpecsSerializer())
    with open(json_path) as f:
        pruned = ser_cfg.backward(json.load(f)["placement"], place.GraphPlacement)

    return pruned


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Re-visualize placement stats from info.json. Dump to revisualized folder in same path."
    )
    parser.add_argument("json_path", type=Path, help="Path to some info.json")
    args = parser.parse_args()

    json_path = Path(args.json_path)
    if not json_path.exists():
        raise FileNotFoundError(f"File not found: {json_path}")

    out_dir = json_path.parent / "revisualized"
    out_dir.mkdir(parents=True, exist_ok=True)

    placement = load_graph_placement(json_path)
    plot_stats(placement, out_dir)

    print(f"Re-visualized stats written to: {out_dir}")


if __name__ == "__main__":
    main()
