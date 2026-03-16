# Theoretical Background — Research & Writing Guide

> **Purpose:** This document provides section-by-section writing guidance, key facts/formulas, and citation notes for Chapter 3: Theoretical Background. Use it alongside `Theoretical_expanded.typ` when writing prose.

---

## 2.1 Convolutional Neural Networks Fundamentals
**Target length:** ~2–3 pages | **Tone:** pedagogical, build from first principles

http://timdettmers.com/2015/03/26/convolution-deep-learning/ convolution overview

### Key content to cover (in order)

**CNN structure, positioning in NN theory**
- Usage of NN, applications, broad types
- Emergence of CNN -> characteristics
- Example structure, main components
- Kernel operations as central processing component

**The convolution operation**
- Define convolution as a sliding dot product of a learnable kernel over input feature maps.
- For a 2D spatial convolution over a single input channel:
  `y[i,j] = Σ_m Σ_n x[i·s + m, j·s + n] · w[m, n]`
  For C_in input channels, sum over channels too.
- Cite: [LBBH98] for canonical formulation; [GBC16, Ch. 9] for formal mathematical treatment.

**Kernel, stride, padding — and the output dimension formula**
- Kernel (F×F): size of the sliding window; small kernels (3×3) dominate modern networks.
- Stride (S): step size of the sliding window — larger stride = smaller output.
- Padding (P): zero-padding added to input borders to control output size. various padding strategies, i.e. tiling
- **Output dimension formula** (along one spatial axis):
  `O = floor((I + 2P - F) / S) + 1`
- Cite: [HZRS16] to motivate 3×3 as the dominant kernel size in practice.

**Input/output channels and feature maps**
- feature maps determine number of spatial dimensions, called feature maps to represent different features (i.e. r,g,b, values, or different extraxcted kernel features)
- Input has C_in channels (e.g. 3 for RGB); each kernel is of shape F×F×C_in.
- Applying K kernels produces an output of shape O×O×K (K output channels).
- Feature maps = the 2D activation grids per channel; each captures a different learned pattern.
- Channel depth grows through the network — early layers detect edges/textures, deeper layers detect semantic features.
  - channel depth reduced i.e. by pointwise convolution

**Forward pass — inference computation and MAC dominance**
- A full forward pass applies successive conv layers: feature maps propagate through the network.
- Core operation is the **Multiply-Accumulate (MAC)**: multiply one input activation by one weight, accumulate.
- Total MACs for one conv layer: `2 · C_in · C_out · F² · O_h · O_w` (the factor of 2 counts both multiply and accumulate).
- MACs are the standard compute proxy because they dominate execution time — e.g. VGG-19 conv layers account for >90% of total compute.
- Cite: [GBC16] for forward pass formulation; mention im2col as a common implementation pattern (matrix multiply).

**Backward pass and parameter updates**
- Training requires computing gradients of the loss w.r.t. weights via backpropagation.
- The backward pass requires storing intermediate activations → significantly more memory than inference alone.
- **This motivates inference-only operation mode in the framework** — no gradients, no parameter updates, lower memory footprint.
- Cite: [RHW86] (one sentence, canonical backprop citation); [GBC16] for full treatment.

**Fixed-point vs floating-point**
- Deployed CNN accelerators typically use fixed-point (INT8, INT4) for efficiency — lower power, higher throughput.
- This framework uses **fp32** because: (a) it directly mirrors NADA's current implementation, (b) avoids quantization as a confounding variable in energy measurements.
- Trade-off: fp32 requires more DSP resources than INT8; resource utilization is higher but results are directly comparable.
- Cite: [LGW+21] for context on quantization vs fp32.

novel counterpoint: Deep Convolutional Neural Network Inference with Floating-point Weights and Fixed-point  https://arxiv.org/abs/1703.03073
  - reduces memory usage and power consumption


---

## 2.2 FPGA Architecture
**Target length:** ~2–3 pages | **Tone:** technical reference — cover what matters for CNN, skip irrelevant details

### Key content to cover (in order)

**Programmable logic fundamentals — LUTs, ALMs, registers**
- FPGA fabric = arrays of programmable logic blocks connected by programmable routing.
- Intel devices use **ALMs (Adaptive Logic Modules)**: 8-input fracturable LUT + 2 embedded adders + 4 registers.
- ALMs can implement any 6-input boolean function, or two independent smaller functions — spatial parallelism at the gate level.
- Ten ALMs form a LAB (Logic Array Block); multiple LABs tile the device.
- Cite: [BB21] for architecture principles; [B+24] for CNN-specific resource discussion.

**DSP blocks — the critical resource for CNN acceleration**
- Intel **variable-precision DSP blocks**: configurable from 18×19 up to 54×54 multiply-accumulate.
- Default CNN config: dual 18×19 mode → two MACs per DSP per clock cycle.
- **Multipumping**: run DSPs at 2× the main clock frequency → double throughput from the same DSP count. Requires a separate clock domain.
- DSP availability is the primary binding constraint for parallelism (P_in × P_out × P_spatial ≤ total DSPs).
- **Arria 10 GX 1150** (first platform): 1,518 DSP blocks (= 3,036 multipliers, 2 per block); 20nm process node; variable-precision DSP architecture. [IntA10]
- **Agilex 7** (second platform): Intel 7 process node (10ESF); uses **DSP blocks with hardened floating-point** — native fp32 support in hardware (vs. Arria 10 which implements fp32 from multiple DSP blocks). Agilex 7 also supports int8/int4 via DSP block chaining. DSP count varies by device variant (e.g. AGF027: ~3,888 DSPs).
- Key architectural difference: Agilex 7 fp32 MAC is a single DSP block operation; on Arria 10, fp32 requires combining multiple DSPs — Agilex 7 is inherently more DSP-efficient for fp32 workloads.
- This difference is expected to manifest in measurable energy differences between the two platforms — one of the cross-platform findings this thesis targets.
- Cite: [B+24]; Intel Arria 10 device overview and Intel Agilex 7 device overview for DSP counts.

**On-chip memory — BRAM / M20K / MLAB blocks**
- Intel Arria 10 uses **M20K** blocks: 20 Kbit each, configurable as various aspect ratios (e.g. 512×40, 1K×20).
- Intel Agilex 7 uses **M20K** blocks as well (same capacity per block), plus **MLABs** for small distributed buffers.
- Used to buffer input feature maps, weights, and partial sums on-chip.
- Memory bandwidth and capacity are a **binding constraint for large channel counts** — when C_in or C_out grows, buffer requirements grow proportionally.
- Also MLAB (Memory Logic Array Block): smaller, distributed — 640 bits per MLAB (10 ALMs × 32×2); same on both devices.
- Cite: [B+24] for M20K specifics.

**Clock domains — multiple domains and multipumping**
- FPGA designs commonly use multiple clock domains (e.g. host interface, core logic, DSP).
- Multipumping **requires** a dedicated high-frequency clock domain for the DSP array — this is architecturally motivated, not optional.
- Clock domain crossings require synchronization logic (e.g. FIFOs, gray-code counters).

**Parallelism and pipelining — why FPGAs suit CNN inference**
- FPGAs exploit **spatial parallelism**: many operations execute simultaneously in dedicated hardware.
- Unlike CPUs (sequential, out-of-order) or GPUs (SIMT massive thread parallelism), FPGAs map data paths directly to silicon.
- Pipelining: computation decomposed into stages, each operating on a different data item per clock → high throughput.
- Suits CNN inference: fixed computation graph, regular memory access patterns, controllable data movement.

**Resource constraints and tradeoffs**
- Increasing P_in or P_out → more DSPs and more M20K buffers consumed.
- Increasing both simultaneously → DSP usage scales as P_in × P_out.
- Practical designs constrained by: (1) DSP count, (2) M20K capacity, (3) routing congestion.
- This motivates the **design space exploration** in this thesis — empirically characterizing where these tradeoffs land in energy space.
- Cite: [BB21] for general resource tradeoffs.

---

## 2.3 SpinalHDL
**Target length:** ~0.5–1 page | **Tone:** concise — state what it is, why it's used, move on

### Key content to cover

**What SpinalHDL is**
- Open-source HDL embedded in **Scala** — a modern multi-paradigm JVM language.
- Generates synthesizable VHDL or Verilog from a Scala program.
- Higher abstraction than VHDL/Verilog: complex buses defined in one line, type-safe hardware generation.

**Parametric hardware generation**
- Scala's type system + SpinalHDL's elaboration-time parameters allow fully programmatic hardware generation.
- Example: P_in, P_out, P_spatial, bit widths, etc. passed as Scala case class parameters → different hardware instances generated automatically.
- This enables the framework's automated configuration sweep: generate, synthesize, deploy, measure — all from parameterized templates.
- More powerful than VHDL generics or Verilog parameters: arbitrary Scala logic (conditionals, loops, data structures) can control what hardware is emitted.

**Why SpinalHDL for this framework**
- NADA is already implemented in SpinalHDL → direct inheritance of conv layer implementations.
- Automated config generation in the framework uses the same parameterization infrastructure.
- No need to write new HDL for each configuration: sweep a parameter → new hardware.

**Citation note:** No formal peer-reviewed paper — cite [SpH-doc] (spinalhdl.github.io) and the **GitHub repository** (github.com/SpinalHDL/SpinalHDL). This is standard practice for open-source tooling.

---

## 2.4 Hardware Mapping
**Target length:** ~3–4 pages | **Tone:** most technically dense section — use concrete examples

### Key content to cover (in order)

**The mapping problem**
- Convolution is naturally expressed as a 7-nested loop: N (batch), C_out, C_in, O_h, O_w, F_h, F_w.
- Hardware cannot execute an unbounded loop nest — must map to finite spatial resources.
- Mapping = deciding which loop dimensions to **unroll** (spatial parallelism) vs **iterate** (time-multiplexed).

**Loop tiling and dataflow**
- **Loop tiling / blocking**: partition large tensors into tiles that fit on-chip memory.
  - Outer tiles: reside in off-chip DRAM / host memory.
  - Inner tiles: buffered in M20K on-chip → low-latency access.
- **Dataflow** = the order data is reused before being evicted from on-chip memory:
  - **Weight-Stationary (WS)**: weights loaded once, kept in registers; activations stream through. Good for small kernel, many activations.
  - **Output-Stationary (OS)**: partial sums accumulated in-place; inputs and weights stream. Minimises output buffer traffic.
  - **Row-Stationary (RS)**: minimises total data movement by reusing all three tensors (input, weight, output). Used in Eyeriss.
- Dataflow choice directly affects memory access patterns → memory bandwidth → power consumption.
- Cite: [Li25] for comprehensive dataflow/tiling review; [CKES17] (Eyeriss) for row-stationary theory; [MCL+17] for formal loop nest analysis on Arria 10 (same device as this thesis).

**Parallelism dimensions — P_in, P_out, P_spatial**
- The three independent axes for spatial unrolling in a conv layer:
  - **P_in** (input channel parallelism): unroll C_in → P_in MAC units process different input channels simultaneously.
  - **P_out** (output channel parallelism): unroll C_out → P_out accumulators produce different output channels simultaneously.
  - **P_spatial** (spatial / kernel parallelism): unroll spatial positions within the kernel.
- Together they determine how many MACs execute per clock cycle: `throughput ∝ P_in × P_out × P_spatial`.
- These are the **constrained parameters** in the framework's design space.
- Cite: [MCL+17] — directly analyzed P_in, P_out, P_spatial on Arria 10 GX 1150.

**Parallelism factor tradeoffs**
- DSP usage: `DSPs = P_in × P_out × (P_spatial terms)` → grows multiplicatively.
- Memory: input buffer size ∝ P_in × tile_size; output buffer size ∝ P_out × tile_size.
- Imbalance: high P_out with low P_in → underutilised input bandwidth; vice versa → stalled output accumulators.
- **Asymmetry in P_in vs P_out is an unexplored dimension in energy characterization** — one of the research gaps this thesis addresses.

**Memory access patterns and power**
- Weight-stationary: weights broadcast to P_in × P_out units → high weight reuse, low weight memory bandwidth.
- Output-stationary: input activations multicast to all P_out accumulators → memory reads proportional to P_out.
- More data movement (regardless of compute) = more switching activity = more dynamic power.
- The connection between memory access patterns and power is a key theoretical motivation for the thesis.

**ONNX as hardware-agnostic model representation**
- **ONNX (Open Neural Network Exchange)**: graph format representing neural networks as DAGs of operators.
- Framework uses ONNX to extract layer configurations (C_in, C_out, kernel size, stride) from trained models in a framework-agnostic way.
- Enables the framework to work with models trained in PyTorch, TensorFlow, etc.
- Keep brief — 1–2 sentences: define ONNX, state its role in layer extraction.
- Cite: **ONNX project** (onnx.ai / github.com/onnx/onnx, 2017).

---

## 2.5 Power and Energy
**Target length:** ~2 pages | **Tone:** precise — definitions matter; connect everything to measurement methodology

### Key content to cover (in order)

**Power vs energy — the fundamental distinction**
- **Power (W)**: instantaneous rate of energy transfer. `P = dE/dt`
- **Energy (J)**: integral of power over time. `E = ∫ P(t) dt`
- For CNN accelerators running different configurations: execution time varies → power alone is misleading.
- **Energy is the correct comparison metric** because it captures the full cost of completing a fixed task.
- Example: config A draws 5W for 10ms = 50mJ; config B draws 8W for 4ms = 32mJ → B is more energy-efficient despite higher power.

**Static power**
- Due to leakage current (subthreshold, gate oxide, etc.) — flows even with no switching activity.
- Temperature-dependent: higher temperature → higher leakage.
- Intel decomposes FPGA power into: *device static* (constant for a given device/temp), *design static* (static power from programmed fabric), *design dynamic*.
- Static power forms a **constant baseline** → must be subtracted from total measurements to isolate the dynamic contribution of the design.
- This is the theoretical basis for the **baseline subtraction methodology** in Chapter 5.
- Cite: [Int12] for static power taxonomy in Intel FPGAs.

**Dynamic power**
- Due to switching activity: every logic transition charges/discharges capacitance, dissipating energy.
- Standard model: `P_dynamic = α · C · V² · f`
  - α = switching activity factor (0–1)
  - C = switched capacitance
  - V = supply voltage
  - f = clock frequency
- In FPGAs: routing resources account for 50–70% of total dynamic power [SKH02] — interconnect dominates, not logic. This finding on Virtex-II has been corroborated across device generations: AN04 cites the same range analytically, and Int12 confirms routing as "a significant portion of total dynamic power" specifically for Intel/Altera devices.
- Cite: [SKH02] for the original empirical measurement; [AN04] for the formal analytical model (P ∝ α·C·V²·f); [Int12] as Intel-specific corroboration.

**Switching activity and data movement**
- Moving data through routing fabric switches capacitances → significant power sink.
- High P_in or P_out → more data fanout → more switching → more dynamic power, even if total MACs is the same.
- Memory access pattern determines how much data movement occurs → connects parallelism strategy to power.

**Board-level vs on-chip power measurement**
- **On-chip measurement**: measures specific supply rails, high temporal resolution, but limited to what the power monitor can access.
  - Arria 10: uses **XADC** (Xilinx convention; Intel equivalent is the on-chip voltage/temperature sensor) or external PMBUS.
  - Agilex 7: uses **Intel FPGA Power Manager** (accessible via `fpgainfo power` on PAC platforms) — reports per-rail power via BMC over PMBUS; lower temporal resolution but convenient.
- **Board-level measurement** (external power meters, current shunts on power rails): captures total board power including: FPGA static, FPGA dynamic, I/O, PCB passives.
- Board-level = higher accuracy for total energy, but cannot attribute power to specific FPGA components.
- **Baseline subtraction** compensates: measure idle board power (no workload), subtract from active measurement → net workload power.
- Cite: [Int12] for why board-level captures total power requiring baseline subtraction.

**Power consumption modeling — why empirical is necessary**
- Analytical models (roofline, linear resource models) predict order-of-magnitude behavior but miss:
  - Routing-dependent switching (layout-specific)
  - Non-linear interactions between parallelism factors
  - Implementation-specific effects (clock tree, place-and-route)
- Vendor tools (Quartus PowerPlay) accurate to ±10% on average when given accurate activity data.
- **Empirical measurement is required for accurate characterization** — this motivates the whole thesis.
- Keep brief: 3–4 sentences. The detailed argument lives in the Research Gap section.

---

## Cross-cutting writing notes

- **Connect each section forward**: end each subsection with 1–2 sentences linking the concept to the framework (e.g. "This is why the framework uses baseline subtraction..." / "P_in and P_out are therefore the primary tunable parameters...").
- **Avoid over-defining**: the reader is assumed to have an EE/CS background. Don't define what a register is; do define what a DSP block is in the context of CNN acceleration.
- **Figures to plan:**
  - 2.1: Convolution diagram (sliding kernel over feature map, annotated with F, S, P, C_in, C_out)
  - 2.2: FPGA resource hierarchy (LUT → ALM → LAB → device, with DSP and M20K callouts)
  - 2.4: Loop nest tiling diagram (outer/inner tile with memory hierarchy labels)
  - 2.4: Parallelism dimension diagram (P_in × P_out array of MAC units)
  - 2.5: Power decomposition (bar chart: device static / design static / design dynamic / baseline subtraction annotation)
