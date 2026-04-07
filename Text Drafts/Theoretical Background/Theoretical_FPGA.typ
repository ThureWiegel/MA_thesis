== @fpga Architecture

@fpga are reconfigurable integrated circuits whose logic function is defined after manufacturing by programming them with a configuration bitstream. Unlike @asic:pl (fixed at fabrication) or @cpu:pl (executing a fixed instruction set), an @fpga can be configured to implement any digital circuit within its resource budget, and reconfigured as requirements change @BB21. This flexibility carries an overhead: circuits realised from programmable logic alone are approximately $40 times$ larger and $4 times$ slower than equivalent @asic implementations @KR06 @BB21. Modern @fpga:pl partially compensate by embedding dedicated *hard blocks* (@dsp multiplier-accumulators and block @sram) which deliver near-@asic efficiency for the specific operations they target. The combination of these hard blocks with the ability to instantiate many parallel compute units across the device fabric makes @fpga:pl a compelling platform for @cnn acceleration @B24, competitive with @gpu:pl on energy efficiency even at floating-point precision @NVSM17. A structural overview of the @fpga resource hierarchy is provided in @fig-fpga-hierarchy.

#figure(
	[FPGA hierarchy figure placeholder. Replace with the final hierarchy diagram.],
	caption: [FPGA resource hierarchy from LUT/ALM/LAB fabric to device-level organization, with DSP and M20K hard blocks highlighted.]
) <fig-fpga-hierarchy>

=== Programmable Logic: ALMs and Routing <sec-fpga-alm>

The Intel @fpga:pl this thesis is based on organise programmable logic into *@alm:pl*. Each @alm contains an @sram\-based, 8-input fracturable @lut (capable of implementing any 6-input boolean function, or two independent smaller functions simultaneously), paired with carry-chain adders and registers @BB21. Ten @alm:pl form a *@lab* that shares local routing and clock signals. @lab:pl tile the device alongside dedicated hard blocks, all connected by a programmable routing fabric. In typical @fpga designs this interconnect accounts for over 50% of both total fabric area and critical path delay @BB21, making routing the dominant bottleneck on achievable clock frequency and the primary concern at high resource utilisation.

=== DSP Blocks: MAC Units and Multipumping <sec-fpga-dsp>

@fpga:pl provide dedicated *@dsp blocks* (pre-fabricated multiplier-accumulator units) for efficient @mac execution. Intel's variable-precision @dsp blocks support configurable precision modes; in the standard dual $18 times 19$ mode used for @cnn inference, one @dsp block delivers two @mac operations per clock cycle @B24. Implementing a multiplier from @lut:pl is possible but consumes far more routing resources and achieves lower clock frequencies, making @dsp blocks the preferred resource for convolution workloads.

A key technique for increasing throughput without adding @dsp blocks is *multipumping*: running the @dsp array in a dedicated clock domain at twice the main design frequency @BB21 @B24. Because @dsp pipeline stages can be clocked faster than the surrounding combinational logic, this doubles the effective @mac throughput from a fixed @dsp count. Multipumping requires a separate @pll\-generated clock domain and synchronisation logic at the domain boundary.

For this thesis, the key point is that fp32 support is more resource-intensive than fixed-point execution on @fpga:pl. Even when variable-precision @dsp modes are available, implementing IEEE 754 operations requires additional datapath logic for exponent alignment, normalisation, and rounding, which increases area and routing pressure relative to integer or fixed-point implementations @BB21 @B24. Because the measurement framework operates in fp32 throughout, this extra cost is treated as a fixed design condition rather than an independent variable.

Here, $P_"in"$, $P_"out"$, and $P_"spatial"$ denote input-channel, output-channel, and spatial parallelism factors, respectively, as defined in @sec-parallelism-dims. 
@dsp availability is the *primary binding constraint* on parallelism: the product $P_"in" times P_"out"$ (and any spatial unrolling) must not exceed the total @dsp count @MCL17.

=== On-Chip Memory

High-throughput inference requires buffering weights, feature map tiles, and partial sums on-chip. Off-chip @dram access latency would stall the @dsp array regardless of parallelism. Both used platforms use *M20K* blocks (20 Kbit of dual-port @sram each, configurable in various aspect ratios) as the primary on-chip memory (@bram) resource, collectively occupying a significant fraction of device area @BB21 @B24. Each device also provides *@mlab*, comprising 640-bit distributed buffers co-located within @lab:pl @BB21 @B24, which suit small FIFOs and shift registers but are too shallow for the weight and activation buffers a @cnn layer requires. M20K consumption scales with $P_"in"$, $P_"out"$, and tile size, making it the secondary binding constraint after @dsp:pl.

=== Parallelism, Pipelining, and Resource Tradeoffs

@fpga:pl execute computation by distributing it across dedicated physical hardware: many operations run simultaneously in fixed data paths rather than executing one at a time on a shared processor. This suits @cnn inference well because the computation graph is static (known at synthesis time), memory access patterns are regular, and the multiply-accumulate structure maps cleanly to a replicated @dsp array @BB21. *Pipelining* complements parallelism: stages process different data items simultaneously, sustaining one result per clock cycle at full utilisation.

All three resource types (@dsp, M20K, @alm/routing) are finite and interact. Doubling both $P_"in"$ and $P_"out"$ multiplies @dsp usage fourfold; memory scales linearly with each; high utilisation increases routing congestion and may prevent meeting the target clock frequency @MCL17. Which resource is exhausted first depends on the specific combination of $P_"in"$, $P_"out"$, $P_"spatial"$ (defined in @sec-parallelism-dims), and layer configuration. Analytical prediction of the energy-optimal configuration is therefore difficult without empirical data, which is the central motivation for the design space exploration in this thesis. Efficiently generating and synthesising the large number of distinct hardware variants that such an exploration requires calls for a programmatic approach to hardware description, introduced in @sec-framework.
