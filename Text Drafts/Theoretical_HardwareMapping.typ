== Hardware Mapping <sec-hardware-mapping>

A convolutional layer is naturally expressed as a seven-deep nested loop: over batch index $N$, output channels $C_"out"$, input channels $C_"in"$, output spatial positions $(O_h, O_w)$, and kernel positions $(k_h, k_w)$. Each innermost iteration performs one MAC. Hardware cannot execute an unbounded loop nest — finite spatial resources must be allocated, and the computation must be scheduled across those resources over time. *Hardware mapping* is the problem of deciding which loop dimensions to *unroll* — allocating dedicated parallel hardware units — and which to *iterate* — time-multiplexing a single unit across multiple values in sequence @Li25. This single decision governs throughput, resource utilisation, memory access patterns, and, critically, energy consumption.

// [FIGURE: 7-nested loop nest of convolution, annotated with which dimensions are unrolled (P_in, P_out, P_spatial) vs. iterated, and where tile boundaries fall.]

=== Loop Tiling and Dataflow

When the full tensor dimensions exceed on-chip memory capacity, the loop nest is *tiled*: each dimension is split into an outer loop iterating over blocks and an inner loop iterating within a block. Outer tiles reside in off-chip DRAM; inner tiles are buffered in on-chip SRAM (M20K blocks in this framework) where access latency is low and energy per read is orders of magnitude lower than a DRAM access @CKES16 @MCL17. Tile sizes are chosen to fit within available on-chip memory, and the order in which tiles are processed determines how many times each loaded value is reused before eviction.

The pattern of data reuse across the three operand tensors — weights, input activations, and output partial sums — is called the *dataflow* of the accelerator. Three canonical strategies cover the primary design points @Li25 @CKES16. In *weight-stationary* (WS) dataflow, a set of kernel weights is loaded into registers once and held fixed while input activations stream past, maximising weight reuse and minimising weight memory bandwidth. In *output-stationary* (OS) dataflow, partial output sums are kept fixed in accumulators while both inputs and weights stream through, minimising the number of partial-sum write-backs to memory. In *row-stationary* (RS) dataflow @CKES16, the computation is partitioned so that each processing element simultaneously reuses a full row of input activations and a full row of kernel weights, minimising total data movement across all three operands at the cost of a more complex interconnect structure.

Dataflow choice determines how frequently each on-chip memory port is accessed per MAC — which translates directly into switching activity in the routing fabric and therefore into dynamic power. This connection is formalised in @sec-power-energy. The NADA framework uses a weight-stationary variant @KKS24; characterising how the resulting memory access pattern interacts with the parallelism factors is a central concern of the energy analysis in Chapter 5.

=== Parallelism Dimensions <sec-parallelism-dims>

Within the tiled loop nest, three independent axes can be spatially unrolled, each corresponding to a dedicated parallelism factor @MCL17:

$P_"in"$ (_input channel parallelism_) unrolls the $C_"in"$ loop: $P_"in"$ MAC units compute different input channels simultaneously, each fed by a distinct slice of the weight and activation buffers.

$P_"out"$ (_output channel parallelism_) unrolls the $C_"out"$ loop: $P_"out"$ accumulators build up different output channels simultaneously, each summing contributions from all $P_"in"$ input channel units.

$P_"spatial"$ (_spatial parallelism_) unrolls one or both kernel spatial dimensions, enabling multiple kernel positions to be evaluated in the same cycle.

Together these determine instantaneous MAC throughput:

$
"throughput" prop P_"in" times P_"out" times P_"spatial"
$

and DSP consumption scales by the same product @MCL17. With $P_"spatial" = 1$ (no spatial unrolling, the common case for $3 times 3$ kernels in this framework), the dominant tradeoff is between $P_"in"$ and $P_"out"$. Both consume the same number of DSPs for a given product, but they differ in memory access pattern: $P_"out"$ replicates the input reads across more accumulators, while $P_"in"$ increases the number of weight values fetched per cycle. The energy implications of this asymmetry — holding $P_"in" times P_"out"$ constant while varying the ratio — are not captured by throughput-centric analysis @MCL17 and constitute a primary research question addressed in Chapter 5.

The specific $P_"in"$ and $P_"out"$ values for each layer are determined by the NADA planner's CP-SAT solver subject to device resource constraints @KKS24. The solver's objective is throughput; it has no energy term. Supplying the planner with empirical energy data indexed by $(P_"in", P_"out")$ — which this thesis provides — would enable energy-aware planning for the first time.

=== Memory Access Patterns and Energy

The relationship between parallelism and energy runs through memory access patterns and switching activity. Each clock cycle, $P_"in"$ input activations and $P_"in" times P_"out"$ weight values must be delivered to the MAC array from on-chip buffers. These reads drive data values through routing wires; the number of routing transitions per cycle scales with the parallelism factors. Since routing accounts for 50-70% of FPGA dynamic power @SKH02 @AN04, and since the $alpha dot C$ product in the dynamic power model scales with how much data moves through the fabric per cycle, parallelism increases power even when total MAC count is unchanged @AN04.

This decoupling of compute and memory power means that two configurations with identical total MAC counts but different $(P_"in", P_"out")$ decompositions can have meaningfully different power profiles. Analytical prediction of this difference from the loop structure alone is unreliable because the actual routing capacitance is layout-dependent — the same logical design can route differently depending on placement, and the resulting capacitance differences are significant @AN04. Empirical measurement is therefore necessary, which motivates the characterisation methodology in Chapter 5.

A trained model is represented in this framework as an *ONNX* (Open Neural Network Exchange) graph @ONNX17, from which each layer's configuration — $C_"in"$, $C_"out"$, kernel size, stride, padding — is extracted. ONNX is a framework-agnostic format supported as an export target by all major training environments, decoupling the measurement framework from any particular training toolchain.
