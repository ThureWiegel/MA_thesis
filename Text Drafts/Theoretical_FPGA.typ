== FPGA Architecture

Field-Programmable Gate Arrays (FPGAs) are reconfigurable integrated circuits whose logic function is defined after manufacture by programming a configuration bitstream. Unlike ASICs (fixed at fabrication) or CPUs (executing a fixed instruction set), an FPGA can be configured to implement any digital circuit within its resource budget, and reconfigured as requirements change. This flexibility, combined with the ability to exploit massive spatial parallelism, makes FPGAs a compelling platform for CNN acceleration.

// [FIGURE: FPGA resource hierarchy — LUT → ALM → LAB → device floorplan, with DSP blocks and M20K blocks called out as distinct hard blocks.]

=== Programmable Logic: ALMs and Routing

Intel FPGAs organise programmable logic into *Adaptive Logic Modules* (ALMs). Each ALM contains an 8-input fracturable LUT — capable of implementing any 6-input boolean function, or two independent smaller functions simultaneously — paired with carry-chain adders and registers. Ten ALMs form a *Logic Array Block* (LAB) that shares local routing and clock signals. LABs tile the device alongside dedicated hard blocks, all connected by a programmable routing fabric whose density and speed ultimately bound achievable clock frequency and routing congestion at high utilisation.

// [CITATION: @BB21 for ALM and LAB architecture.]

=== DSP Blocks: MAC Units and Multipumping <sec-fpga-dsp>

FPGAs provide dedicated *DSP blocks* — pre-fabricated multiplier-accumulator units — for efficient MAC execution. Intel's variable-precision DSP blocks support configurable precision modes; in the standard dual 18×19 mode used for CNN inference, one DSP block delivers two MAC operations per clock cycle. Implementing a multiplier from LUTs is possible but consumes far more routing resources and achieves lower clock frequencies, making DSP blocks the preferred resource for convolution workloads.

A key technique for increasing throughput without adding DSP blocks is *multipumping*: running the DSP array in a dedicated clock domain at twice the main design frequency. Because DSP pipeline stages can be clocked faster than the surrounding combinational logic, this doubles the effective MAC throughput from a fixed DSP count. Multipumping requires a separate PLL-generated clock domain and synchronisation logic at the domain boundary — it is an architectural mode that changes the synthesised clock tree, not merely a runtime setting.

The two target platforms differ importantly in their fp32 support. The *Intel Arria 10 GX 1150* (~3,036 DSP blocks, 20nm) has no native fp32 DSP support: a single fp32 MAC requires chaining multiple DSP blocks because the 24-bit mantissa of a single-precision float exceeds the 18-bit multiplier width. The *Intel Agilex 7* (Intel 7 process node) introduces *hardened fp32 in the DSP block itself*, so one DSP block handles one fp32 MAC natively. Since this framework operates in fp32 throughout, the Agilex 7 is inherently more DSP-efficient for this workload — a difference expected to manifest in measurably lower DSP utilisation and power, and one of the cross-platform findings this thesis targets.

// [CITATION: @B+24 for DSP architecture; Intel Arria 10 and Agilex 7 device overviews for DSP counts.]

DSP availability is the *primary binding constraint* on parallelism: the product $P_"in" times P_"out"$ (and any spatial unrolling) must not exceed the total DSP count.

=== On-Chip Memory: M20K Blocks

High-throughput inference requires buffering weights, feature map tiles, and partial sums on-chip. Off-chip DRAM access latency would stall the DSP array regardless of parallelism. Both platforms use *M20K* blocks (20 Kbit of dual-port SRAM each, configurable in various aspect ratios) as the primary on-chip memory resource. M20K consumption scales with $P_"in"$, $P_"out"$, and tile size, making it the secondary binding constraint after DSPs. When channel counts grow large enough to exhaust on-chip memory, the design must tile the computation — processing subsets of channels sequentially — reducing effective parallelism.

// [CITATION: @B+24 for M20K specifics.]

=== Spatial Parallelism, Pipelining, and Resource Tradeoffs

FPGAs map computation directly to spatial hardware: many operations execute simultaneously in dedicated, fixed data paths. This suits CNN inference well because the computation graph is static (known at synthesis time), memory access patterns are regular, and the multiply-accumulate structure maps cleanly to a replicated DSP array. *Pipelining* complements parallelism — stages process different data items simultaneously, sustaining one result per clock cycle at full utilisation.

All three resource types (DSP, M20K, ALM/routing) are finite and interact. Doubling both $P_"in"$ and $P_"out"$ multiplies DSP usage fourfold; memory scales linearly with each; high utilisation increases routing congestion and may prevent meeting the target clock frequency. Which resource is exhausted first depends on the specific combination of $P_"in"$, $P_"out"$, $P_"spatial"$, and layer configuration. Analytical prediction of the energy-optimal configuration is therefore difficult without empirical data — a central motivation for the design space exploration in this thesis.

// [CITATION: @BB21 for resource tradeoffs.]
