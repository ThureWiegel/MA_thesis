# Related Work — Research & Writing Guide

> **Purpose:** Section-by-section writing guidance, key claims to make, papers to cite, and framing notes for Chapter 4: Related Work. Use alongside `Related_expanded.typ`.

---

## Overall framing strategy

Related Work should do two things simultaneously:
1. **Situate the thesis** — show you know the field and have surveyed it properly.
2. **Build toward the Research Gap** — every section should leave the reader with an open question that your thesis answers.

The final section (Research Gap) should feel *inevitable* given what came before — not like a surprise claim.

---

## 3.1 CNN Accelerators
**Target length:** ~1–2 pages | **Tone:** high-level survey; set the stage

### Narrative arc
General-purpose CPUs are inadequate → specialized hardware emerged → four main platforms, each with tradeoffs → FPGAs occupy a specific niche → common cross-platform optimizations exist.

### Key content

**Why CPUs are insufficient**
- CNNs are compute-bound (billions of MACs per inference) and memory-bound (large weight tensors, repeated activation reads).
- CPUs: sequential execution, general-purpose caches not optimized for convolutional access patterns, high per-operation overhead.
- A single ResNet-50 inference requires ~4 GFLOP — too slow for real-time at practical power budgets on CPU.

**Platform comparison**
| Platform | Parallelism | Power | Flexibility | Development cost |
|---|---|---|---|---|
| **GPU** | Massive SIMT (thousands of threads) | High (~150–300W) | High (any kernel) | Medium |
| **NPU** | Fixed-function, systolic arrays | Low | Low (fixed ops) | Low |
| **ASIC** | Custom, maximum efficiency | Lowest | None | Very high |
| **FPGA** | Spatial, configurable | Medium (~10–30W for accelerator) | High | Medium |

- FPGAs sit in the middle: reconfigurable like GPUs, approaching ASIC efficiency for targeted workloads.
- Key FPGA advantage: can be retargeted per-workload, no NRE cost, deployable in smaller volumes than ASIC.

**Common cross-platform optimization strategies (brief)**
- **Quantization**: reduce operand bit-width (fp32 → INT8 → INT4) — lower compute, lower memory, lower power.
- **Pruning**: remove near-zero weights to reduce computation — creates sparsity.
- **Operator fusion**: merge adjacent layers (e.g. conv + BN + ReLU) to reduce memory round-trips.
- Mention as context; detailed FPGA-specific strategies covered in Section 3.2.

**Citation notes:** No single key paper to cite here — this is background survey material. Use **Boutros et al. (2024)** for FPGA-specific claims; mention GPU/NPU/ASIC comparatively without needing specific citations for well-known facts.

---

## 3.2 FPGA Accelerators
**Target length:** ~3–4 pages | **Tone:** specific — name key systems, cite them, discuss what they contribute

### Narrative arc
Milestone systems established the field → dataflow architecture choices drive efficiency → common optimization techniques → prior work on parallelism strategies → known limitations → leads to Research Gap.

### Key content

**Milestone systems — reference anchors for the field**
- **Eyeriss (Chen et al., 2017)**: 168-PE spatial array with row-stationary dataflow; introduced the framework for reasoning about data reuse and energy efficiency in CNNs. First systematic energy analysis of a CNN accelerator.
- **FINN (Umuroglu et al., 2017 / AMD)**: targets ultra-low-precision (binary/ternary) CNNs on FPGAs; weight-stationary dataflow; streaming pipeline architecture. Open-source, widely used for edge inference.
- **hls4ml**: HLS-based compiler from trained models to FPGA IP cores; used in HEP and ML edge deployments. Layer-by-layer streaming pipeline; supports quantization-aware training.
- These establish three paradigmatic design points: energy-efficiency analysis (Eyeriss), ultra-low-precision streaming (FINN), model-to-hardware automation (hls4ml).
- Cite: **Chen et al. (2017)** for Eyeriss; for FINN and hls4ml use their respective papers/documentation.

**Dataflow architectures on FPGAs**
- FPGA accelerators implement the same dataflow choices as covered in Section 2.4 (WS, OS, RS) — cite the connection.
- Weight-stationary: common in throughput-focused designs because weights can be stored in distributed LUT-RAM.
- Row-stationary: maximises reuse but requires complex PE interconnect — harder to implement on FPGAs than ASIC.
- Dataflow determines memory access frequency → BRAM bandwidth utilization → dynamic power.
- This thesis uses a specific dataflow inherited from NADA — characterize how it fits in this taxonomy.

**Optimization techniques specific to FPGAs**
- **Loop unrolling**: map parallelism dimensions directly to hardware (P_in, P_out unrolling = multiple MAC units).
- **Pipelining**: deep pipelines at each DSP to maximize clock frequency → higher throughput.
- **Memory tiling**: tile feature maps to fit in M20K → balances bandwidth vs. on-chip capacity.
- **Quantization for FPGAs**: INT8/INT4 enables more MACs per DSP (pack two INT8 multiplies into one INT16 DSP slot); trades accuracy for efficiency.

**Prior work on parallelism strategies**
- **Ma et al. (2017)**: systematic analysis of P_in, P_out loop unrolling on Arria 10 GX 1150 — same device. Focused on throughput optimization; energy characterized only at optimal throughput point, not across the full parameter space.
- Other works typically fix parallelism to maximize throughput, then report a single energy/power figure.
- **Key gap setup**: prior work treats parallelism as a means to throughput, not as an independent variable in energy characterization. The energy implications of *imbalanced* P_in vs P_out have not been systematically studied.

**Comparison to GPUs**
- FPGAs: lower peak throughput but better throughput-per-watt for specific workloads; deterministic latency; reconfigurability.
- GPUs: higher absolute throughput; harder to achieve low power for small batch sizes; not reprogrammable.
- For edge/embedded deployments: FPGAs often win on power budget; for data center: GPUs dominate raw throughput.

**Limitations and challenges (sets up gap)**
- Scaling to large models: on-chip memory limits how much of the network fits; multi-FPGA or streaming designs needed.
- Memory bandwidth bottleneck: when C_in or C_out is large, BRAM becomes the binding constraint.
- Synthesis time: Quartus place-and-route can take hours — limits design space exploration cycles.
- **Lack of standardized benchmarking**: different platforms, toolchains, precision levels, and measurement methods make cross-study comparison almost impossible.

---

## 3.3 NADA
**Target length:** ~2–3 pages | **Tone:** specific and detailed — this is your group's framework, so you can be precise

> **Note:** NADA is an internal/unpublished project. Cite it as an internal technical report or working group project (confirm with supervisors how to reference it). The search did not return public results for NADA specifically.

### Key content

**Purpose and goal**
- NADA is a framework for designing, synthesizing, and deploying CNN accelerators on FPGA hardware, targeting network-attached operation.
- Goal: automate the path from a trained neural network to a running hardware accelerator — planning → synthesis → deployment.
- Key design philosophy: parameterizable hardware generation via SpinalHDL enables efficient design space traversal.

**Workflow**
- **Planning phase**: given a target CNN (ONNX model) and hardware constraints (device, resource budget), NADA's planner determines parallelism factors (P_in, P_out) for each layer.
- **Synthesis phase**: SpinalHDL generates RTL for the configured accelerator; Quartus Prime synthesizes and places.
- **Deployment phase**: generated bitstream deployed to FPGA; host-side control handles inference requests.
- The measurement framework in this thesis **hooks into the synthesis phase** — it extends NADA's parameter sweep with automated energy measurement.

**CNN implementation specifics — the parallelism model**
- NADA maps each conv layer to a spatial array with configurable P_in and P_out.
- The parallelism model is identical to Section 2.4: P_in unrolls C_in, P_out unrolls C_out.
- fp32 datatype used throughout — connects to Section 2.1 discussion on fixed-point vs fp32.
- This thesis inherits NADA's conv layer implementation directly — what is measured is NADA's hardware.

**Power estimation in NADA — the critical gap**
- NADA's planner currently **lacks an empirical power model**.
- Existing power estimation (if any) relies on Quartus PowerPlay — known to have ±10% accuracy, and requires complete synthesis to generate.
- The planner cannot currently optimize for energy efficiency — only for throughput given resource constraints.
- **This thesis directly addresses this gap**: the measurement data produced here will feed back into NADA's solver as an empirical energy model.

**Limitations**
- Maximum throughput currently constrained by [specific NADA limitations — fill in from internal knowledge].
- Supported layer types: convolutional layers; other operators (BN, ReLU, pooling) handled separately.
- Power estimation accuracy: currently relies on simulation, not measurement.

**Relation to this thesis**
- The measurement framework is an extension of NADA's infrastructure.
- Inherited: conv layer RTL, SpinalHDL parameterization, Quartus synthesis flow.
- Added: automated configuration generation, measurement infrastructure, data pipeline, energy characterization methodology.

---

## 3.4 Power Measurement Methodologies
**Target length:** ~2 pages | **Tone:** methodological survey — ground your measurement choices in prior art

### Key content

**Common measurement techniques**

| Technique | Platform | Resolution | Accuracy |
|---|---|---|---|
| External power meter | Wall/PSU level | Low (~100ms) | Medium |
| Board-level current shunts | Power rail on PCB | Medium (~1ms) | High |
| On-chip voltage sensor / XADC | Arria 10 — specific supply rails | High (~1μs) | Medium (±5–10%) |
| Intel FPGA Power Manager (`fpgainfo`) | Agilex 7 — via BMC/PMBUS | Low–medium (~100ms) | Medium |
| Vendor simulation (PowerPlay / Power Analyzer) | Simulation (both platforms) | N/A | ±10% |

- Thesis uses **board-level current/voltage sensing** on specific power rails → medium temporal resolution, high accuracy for aggregate FPGA power.
- Arria 10 on-chip sensor: measures VCCINT and other rails — useful for attribution but misses some components.
- Agilex 7: Intel FPGA Power Manager exposes per-rail readings via BMC — convenient but coarser temporal resolution than direct shunt measurement.
- Board-level measurement captures total device power → requires baseline subtraction (justified in Section 2.5).

**On-chip vs board-level tradeoffs**
- On-chip: granular (per-rail), high-frequency sampling, but only samples what the monitor can see — misses some components.
- Board-level: captures total power including I/O, transient currents, static components, but lower temporal resolution.
- For energy characterization at the **layer granularity**: board-level with careful baseline subtraction is the standard approach.
- Cite: **Towards Power Characterization of FPGA (arXiv:2304.05326)** for on-chip vs board-level discussion; UPM paper on power measurement methodology for FPGA devices.

**Analytical power models**
- Roofline model: bounds achievable performance/efficiency based on arithmetic intensity vs memory bandwidth.
- Linear resource models: P ∝ DSPs_used × f + M20K_accessed × BW — intuitive but ignores routing effects.
- Why insufficient: routing accounts for 60% of dynamic power (Shang 2002) and is highly layout-dependent — cannot be predicted analytically from RTL.
- Vendor models (PowerPlay) require: (a) completed synthesis, (b) accurate switching activity annotation — impractical during planning phase.

**Existing energy characterization studies on FPGAs**
- Most characterization studies report full-network benchmarks (e.g. VGG-16 on Arria 10 at X GOPS/W) rather than isolated layer behavior.
- A few works characterize power vs. frequency or power vs. precision, but not across a systematic (C_in, C_out, kernel_size, stride) parameter space.
- No prior work found that systematically sweeps parallelism factors (P_in, P_out) for energy characterization on a fixed conv layer type.

**Evaluation metrics**
- **Power (W)**: peak and average active power — useful but execution-time dependent.
- **Energy (J)**: preferred metric for comparing configurations with varying execution times.
- **ΔPWR (W)**: net power above idle baseline — isolates workload contribution, removes static offset. This thesis's primary reported metric.
- **Energy efficiency (GOPS/W, GFLOP/J)**: normalizes by compute throughput — enables cross-platform comparison.
- Cite: **Anderson & Najm (2004)** for evaluation metric discussion; **Shang et al. (2002)** for switching activity model.

---

## 3.5 Research Gap
**Target length:** ~1–2 pages | **Tone:** assertive — this is your contribution claim, be precise

### Narrative structure
Layer-level gap → comparability gap → parallelism asymmetry gap → automation gap → benchmarking philosophy gap → your contribution.

### Key points to make (one paragraph each, or two shorter paragraphs)

**Lack of layer-level characterization**
- Prior work benchmarks full networks or fixed accelerator architectures.
- No systematic energy characterization of isolated conv layers across a real-world motivated parameter space.
- This makes it impossible to build a planner-compatible energy model at layer granularity.

**Comparability issues**
- Different platforms (Xilinx vs Intel, Arria 10 vs Virtex-7), precision levels (INT8 vs fp32), measurement methods (on-chip vs board-level), and toolchains make cross-study comparison unreliable.
- No standardized methodology for reproducible FPGA energy characterization.
- This thesis targets one platform (Arria 10 + Agilex 7) with one methodology — enabling direct comparison within the parameter space.

**Parallelism asymmetry unexplored**
- Prior work optimizes P_in and P_out jointly for maximum throughput at a given resource budget.
- The energy implications of *imbalanced* P_in vs P_out — same resource cost, different energy profile — have not been studied.
- This is a practical concern for NADA's solver: is it always better to balance P_in and P_out, or can asymmetric allocations be more energy-efficient?

**Lack of automated measurement frameworks**
- Existing characterization work is manual: write RTL, synthesize, run, measure, record — not reproducible or scalable.
- No prior CI/CD-integrated or automated framework for FPGA energy characterization of CNN layers.
- This thesis's primary engineering contribution is the automated, reproducible measurement framework itself.

**Benchmarking philosophy**
- Most FPGA accelerator papers report peak throughput (max GOPS, max GFLOP/s) rather than characterizing behavior across the operating space.
- Energy efficiency is often reported only at the peak throughput point — not across the design space.
- This thesis characterizes energy *across* the parameter space, not just at the optimum — enabling data-driven design decisions.

**Contribution statement** (tie it all together)
This thesis contributes:
1. An automated, reproducible framework for layer-level energy characterization of FPGA conv layers.
2. A systematic empirical dataset covering [N] parameter configurations across two FPGA platforms.
3. Analysis of parallelism factor effects on energy consumption, including P_in/P_out asymmetry.
4. An empirical energy model suitable for integration into NADA's planning solver.

---

## Writing notes for Related Work

- **Cite specific works, not just categories.** Don't write "many papers have shown X" — name them.
- **Avoid direct comparison tables in prose** — a small table is fine if comparing 3+ dimensions, but prose should explain *why* things differ, not just list that they do.
- **The gap section should be forward-looking** — each gap maps to a chapter of your thesis. Show that the structure is deliberate.
- **NADA confidentiality**: check with supervisors whether NADA has a citable report/internal reference or if it should simply be described as "the NADA framework (unpublished, internal working group project)."
- **Reference folder**: when you add PDFs, prioritize:
  - Ma et al. (2017) ACM FPGA — same device, most directly related
  - Chen et al. (2017) Eyeriss — foundational energy analysis
  - Boutros et al. (2024) arXiv — FPGA architecture for deep learning
  - Li (2025) arXiv:2505.08992 — dataflow/tiling review
  - Shang et al. (2002) + Anderson & Najm (2004) — power models
