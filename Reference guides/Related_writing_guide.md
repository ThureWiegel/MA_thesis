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

**Citation notes:** No single key paper to cite here — this is background survey material. Use [B+24] for FPGA-specific claims; mention GPU/NPU/ASIC comparatively without needing specific citations for well-known facts.

---

## 3.2 FPGA Accelerators
**Target length:** ~3–4 pages | **Tone:** specific — name key systems, cite them, discuss what they contribute

### Narrative arc
Milestone systems established the field → dataflow architecture choices drive efficiency → common optimization techniques → prior work on parallelism strategies → known limitations → leads to Research Gap.

### Key content

**Milestone systems — reference anchors for the field**
- **Eyeriss [CKES17]**: 168-PE spatial array with row-stationary dataflow; introduced the framework for reasoning about data reuse and energy efficiency in CNNs. First systematic energy analysis of a CNN accelerator.
- **FINN (Umuroglu et al., 2017 / AMD)**: targets ultra-low-precision (binary/ternary) CNNs on FPGAs; weight-stationary dataflow; streaming pipeline architecture. Open-source, widely used for edge inference.
- **hls4ml**: HLS-based compiler from trained models to FPGA IP cores; used in HEP and ML edge deployments. Layer-by-layer streaming pipeline; supports quantization-aware training.
- These establish three paradigmatic design points: energy-efficiency analysis (Eyeriss), ultra-low-precision streaming (FINN), model-to-hardware automation (hls4ml).
- Cite: [CKES17] for Eyeriss; for FINN and hls4ml use their respective papers/documentation.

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
- [MCL+17]: systematic analysis of P_in, P_out loop unrolling on Arria 10 GX 1150 — same device. Focused on throughput optimization; energy characterized only at optimal throughput point, not across the full parameter space.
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

> **Citation:** Kreowsky, P., Knapheide, J., Stabernack, B.: "An Approach Towards Distributed DNN Training on FPGA Clusters." In: Fey, D. et al. (eds.) ARCS 2024. LNCS, vol. 14842, pp. 18–32. Springer, Cham (2024). https://doi.org/10.1007/978-3-031-66146-4_2
> NADA is **published** — cite it formally as above (peer-reviewed, LNCS proceedings).

> **Also note:** The underlying accelerator socket framework that NADA builds on is cited as [21] in that paper: Steinert, F., Schelten, N., Schulte, A., Stabernack, B.: "Hardware and software components towards the integration of network-attached accelerators into data centers." IEEE, Kranj (2020). Reference this if describing the CCI/UDP layer.

### Key content

**Purpose and goal**
- NADA is a framework for flexible and scalable DNN **training** on clusters of FPGA-based network-attached accelerators, using layer parallelism (LP) as the primary parallelization strategy.
- Individual layers of the CNN are mapped onto separate FPGAs; feature maps and gradients are streamed between devices over Ethernet during forward and backward passes.
- Uses **Online Normalization** instead of Batch Normalization — BN is incompatible with tightly-pipelined LP because it operates batch-wise; ON computes a running average and is frame-compatible. (~3% accuracy drop vs BN on MobileNetV2/ImageNet.)
- Built on an underlying accelerator framework (Steinert et al., 2020) that provides DRAM access, a UDP/IP stack, and a Command Control Interface (CCI) accessible via PCIe or Ethernet.

**Four-step tool flow: Plan → Implement → Build → Run**
- **Plan**: takes a Python CNN model description + cluster description (.ry files); places each layer on one FPGA in the cluster. Uses **CP-SAT solver (Google OR-Tools)** to maximize achievable throughput `t` subject to device-specific resource constraints per FPGA:
  - On-chip RAM ≤ M
  - DSPs ≤ D
  - DRAM bandwidth ≤ B
  - Ethernet bandwidth ≤ C
  - Network connections per FPGA ≤ P (max 8, switch-limited)
  - Branching constraint: joining branches must have equal network hop counts
  - Binary search over `t`; feasibility checked by CP-SAT at each candidate value
  - Emits per-device JSON files with layer specs including `leftChannelPar` (P_in), `rightChannelPar` (P_out), `cpf` (cycles per frame)
- **Implement**: SpinalHDL elaborates the parametrized RTL for each layer from the JSON spec; emits Verilog.
- **Build**: Quartus Prime synthesizes and place-and-routes each device's Verilog; generates bitstreams. (~24 min planning + ~3 h synthesis on AMD EPYC-7443 for the Arria 10 evaluation.)
- **Run**: bitstreams deployed; training script discovers FPGAs on the network by unique socket ID; inputs written to FPGA 0 via PCIe; all FPGAs signal `frameStart` to begin each frame; parameters updated via CCI after each batch.

**Device-specific resource constraints** (the planner takes these as inputs — they change per target device):

| Resource | Arria 10 GX 1150 (paper) | Agilex 7 (this thesis) |
|---|---|---|
| On-chip RAM (total) | 55 Mb | TBD |
| On-chip RAM (for planning) | 35 Mb | TBD |
| DSPs | 4,518 | ~8,000 (codebase comment) |
| DRAM bandwidth | 50 Gbps | TBD |
| Ethernet bandwidth | 40 Gbps | TBD |
| Clock rate | 100 MHz | TBD |
| UDP data width | 256 bits | 512 bits (from source) |

- The 20 Mb headroom on Arria 10 (55→35 Mb) accounts for UDP/PCIe stack overhead not captured by the resource estimator — a similar correction factor will likely apply on Agilex 7.
- Agilex 7 DSP blocks natively support fp32 multiply-accumulate (vs. Arria 10 which composes fp32 from multiple DSP blocks) — the DSP count consumed per P_in×P_out MAC unit will differ between platforms, directly affecting the binding constraint.
- **For writing**: present the constraint structure generically in prose, then populate the device-specific values in a table. This makes the NADA description platform-agnostic while the evaluation chapter handles the per-device numbers.

**CNN implementation specifics — the parallelism model**
- The conv layer (`ConvGenerics` in SpinalHDL) is parameterized by: `leftChannelPar` (P_in), `rightChannelPar` (P_out), `spatialPar` (kernel spatial unrolling), `replication` (pipeline depth compensation for backward pass), `cpf` (cycles per frame — controls throughput via output rate limiting), `useMultipumping` (enables 2× DSP clock for higher MAC throughput).
- The matrix multiply core (`MatrixMult.getMM`) operates at mpClk (2× base clock) when multipumping is enabled — the DSP array runs at a dedicated high-frequency clock domain.
- fp32 (single-precision floating-point) throughout — connects to Section 2.1; `Floating32` type in SpinalHDL maps to IEEE 754 single-precision.
- The `inferenceOnly` flag in `LayerProperties` removes backward pass hardware (no gradient, no parameter update logic) — halves resource cost for inference-only deployments. The measurement framework uses inference-only mode.
- Resource estimation (`CollectLayerResources`) runs SpinalHDL elaboration without synthesis to count DSPs and memory — enables fast pre-synthesis resource estimates for the planner.

**Evaluation results (from the paper)**
- Six Arria 10 GX 1150 FPGAs connected via 40 Gbps Ethernet (Mellanox SN2100 switch).
- Trained MobileNetV2 on ImageNet for 100 epochs: 395 fps actual throughput (35.9% of theoretical max of 1,000 fps) at 100 MHz.
- Compared to Tesla V100 GPU (831 fps): NADA achieves **3× better compute efficiency** and **5× better DRAM bandwidth efficiency**, despite lower absolute throughput.
- Key bottleneck: DRAM bandwidth (>90% utilization per device with MP4 planning).
- BRAM block count is the real binding constraint, not on-chip RAM bits — Quartus may remap exhausted BRAM into registers (highly undesirable), making bit-level planning thresholds unreliable.

**Power estimation in NADA — the critical gap**
- The planner's resource model covers: on-chip RAM, DSPs, DRAM bandwidth, Ethernet bandwidth — **no power or energy term**.
- The CP-SAT objective maximizes throughput `t`; there is no energy-efficiency objective or constraint.
- Quartus PowerPlay can estimate power post-synthesis but: (a) requires completed synthesis, (b) needs accurate switching activity, (c) is too slow to embed in the planning loop.
- **This thesis directly addresses this**: `PowerMeasurementLayer` (already in the NADA codebase) synthesizes a standalone conv layer with random input stimulation and runs it for a configurable duration — yielding empirical power measurements. These measurements, indexed by `(leftChannelPar, rightChannelPar, kernelShape, cpf, frequency, device)`, form the empirical energy model to be integrated into the planner.

**Limitations**
- Currently runs at 100 MHz — not yet timing-optimized; higher frequencies would substantially improve throughput.
- On-chip RAM (bit count) is a poor planning proxy; BRAM block count should be used but requires more accurate estimation (identified as future work in the paper).
- Supported layer types: Conv, Bias, ReLU, Add, Dense, Depthwise, Pointwise, MaxPool, GlobalAvgPool, Flatten, Softmax, SoftCrossLoss, OnlineNormalization, Upsample, Downsample, Concat — covers standard CNN operators; transformers not supported.
- Inference-only mode not yet evaluated for standalone deployment (paper focused on training).

**Relation to this thesis**
- Inherited from NADA: conv layer RTL (SpinalHDL), parallelism parameterization (P_in, P_out, cpf, multipumping), Quartus synthesis flow, `PowerMeasurementLayer` measurement harness, resource estimation infrastructure.
- Added by this thesis: automated parameter space sweep generation, measurement data pipeline, energy characterization methodology, empirical energy model construction.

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
- Why insufficient: routing accounts for 60% of dynamic power [SKH02] and is highly layout-dependent — cannot be predicted analytically from RTL.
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
- Cite: [AN04] for evaluation metric discussion; [SKH02] for switching activity model.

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
- **Reference folder**: when you add PDFs, prioritize:
  - [MCL+17] Ma et al. (2017) ACM FPGA — same device, most directly related
  - [CKES17] Chen et al. (2017) Eyeriss — foundational energy analysis
  - [B+24] Boutros et al. (2024) arXiv — FPGA architecture for deep learning
  - Li (2025) arXiv:2505.08992 — dataflow/tiling review
  - [SKH02] + [AN04] — power models

---

## Additional papers from arcs2024.pdf worth citing

**"Idle is the New Sleep: Configuration-Aware Alternative to Powering Off FPGA-Based DL Accelerators During Inactivity"**
Chao Qian, Christopher Cichiwskyj, Tianheng Ling, Gregor Schiele — ARCS 2024, pp. 161–176
- Directly relevant to Section 3.4 / Research Gap: addresses FPGA DL accelerator power management during idle periods, proposing partial reconfiguration strategies as an alternative to full power-off.
- Cite in Section 3.4 (power measurement) and Research Gap: demonstrates the field's interest in FPGA accelerator energy management and the lack of systematic characterization that would enable such optimizations.
- Same proceedings volume as the NADA paper — cite as: In: Fey, D. et al. (eds.) ARCS 2024. LNCS, vol. 14842, pp. 161–176. Springer, Cham (2024).

**"The Power of Training: How Different Neural Network Setups Influence the Energy Demand"**
Daniel Geißler, Bo Zhou, Mengxi Liu, Sungho Suh, Paul Lukowicz — ARCS 2024, pp. 33–47
- Evaluates energy impact of training hyperparameters and learning paradigms across HPC hardware; key finding: suboptimal hyperparameters can consume up to 5× more energy than optimal setup.
- Relevant context for the Research Gap: confirms that energy is highly sensitive to configuration choices — motivating systematic layer-level characterization on FPGAs.
- Cite in Research Gap section as evidence that energy characterization across the configuration space is an active and important problem.
- Same proceedings: pp. 33–47. https://doi.org/10.1007/978-3-031-66146-4_3
