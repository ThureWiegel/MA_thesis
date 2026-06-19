# nada_data — energy measurement data + evaluation

Hardware power/throughput measurements for the energy-aware-planning application example in the
paper, plus the scripts to reproduce the evaluation.

## Data

`data/mobilenet_bs256_x10/` — MobileNetV2 (cache-optimized) training on a three-board Agilex 7
cluster, **energy-aware** vs **baseline** (no energy cost) planning, batch size 256, **10
iterations** per build. For each iteration there are two files:

- `<i>-bs-256-log-<build>.json` — raw per-rail power traces (`{"t","p"}` samples per device).
- `<i>-bs-256-log-<build>-stats.json` — timing/throughput metadata (`t_idle_start/stop`,
  `t_start/stop`, `mean_fps`, `target_fps`, `batch_size`, cluster `configuration`).

Build variants: `…-2026-06-18-18-55-38` (energy-aware) and `…-noenergycost-…-42` (baseline).

## Run the evaluation

```sh
uv run python evaluate_power_variance.py data/mobilenet_bs256_x10   # mean power / fps / mJ-per-frame table
uv run python idle_active_power.py                                  # P_idle vs P_active, dP, energy/frame
```

## Regenerate the paper table (Table 1)

The application-example table in the paper is generated from the data with a single command:

```sh
uv run python gen_application_table.py   # writes application_table.typ
```

The paper (`../paper.typ`) includes it via `#include "nada_data/application_table.typ"`, so the
table always reflects the measurement data.

Expected headline (10-iteration means, run-to-run variation < 0.4 %), summed over the **three
FPGA boards** (host server and 100G switch excluded, matching the paper's board-level
differential-energy methodology):

| Variant      | fps    | P_idle  | P_active | dP     | mJ/frame |
|--------------|--------|---------|----------|--------|----------|
| baseline     | 1529.5 | 149.7 W | 198.6 W  | 48.9 W | 129.9    |
| energy-aware | 1590.8 | 149.5 W | 199.6 W  | 50.1 W | 125.5    |

Energy-aware planning lowers energy per frame by 3.4 % via +4.0 % throughput; the differential
energy per frame (dP / fps) is essentially unchanged (32.0 vs 31.5 mJ), so the saving comes
from amortising the dominant idle power (~75 % of P_active) over more frames.

(`evaluate_power_variance.py` reports the broader `fpga+switch` mjpf metric, 131.1 → 126.7,
which scales in the network switch; `idle_active_power.py` is board-only.)

## Layout

- `evaluate_power_variance.py` — entry point (vendored unmodified from the NADA repo).
- `nada/power_eval.py` — evaluation logic (vendored unmodified from the NADA repo).
- `nada/hardware.py`, `epg.py` — minimal shims so the vendored scripts run without a full NADA
  install (`device_name_alternation` for build-name parsing; `CIResources` is a typing alias).
- `idle_active_power.py` — standalone active-vs-idle power / energy-per-frame analysis (stdlib only).
