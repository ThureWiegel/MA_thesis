== Hardware Mapping <sec-hardware-mapping>

A convolution accelerator on an @fpga is built around a fixed array of @dsp-backed @mac units fed from on-chip @sram buffers holding weights and activations. Unlike a @cpu or @gpu, which execute a stream of instructions on shared compute resources, an @fpga designer instantiates a specific number of compute units at synthesis time; that count is fixed for the lifetime of a bitstream. The central hardware mapping problem is therefore how to partition the convolution workload across these finite resources: which dimensions of the computation to *unroll* into dedicated parallel hardware, and which to *iterate* in sequence across a smaller unit count @MCL17 @GZY19.

This decision can be reasoned about through the convolution loop nest, which spans seven dimensions: batch ($N$), output channels ($C_"out"$), input channels ($C_"in"$), output spatial positions $(O_h, O_w)$, and kernel positions $(k_h, k_w)$. Each innermost step performs one @mac. Unrolling a dimension by factor $P$ instantiates $P$ parallel units and reduces the number of sequential iterations by the same factor. The choice of which dimensions to unroll, and by how much, determines @dsp count, on-chip memory requirements, memory access patterns, and energy consumption. In the @nada convolution implementation reused in this work, these unrolling factors are exposed as three parallelism parameters: input-channel parallelism $P_"in"$, output-channel parallelism $P_"out"$, and spatial parallelism $P_"spatial"$ (implemented as `leftChannelPar`, `rightChannelPar`, and `spatialPar`).

// [FIGURE: 7-nested loop nest of convolution, annotated with which dimensions are unrolled (P_in, P_out, P_spatial) vs. iterated, and where tile boundaries fall.]

=== Parallelism Dimensions and Resource Costs <sec-parallelism-dims>

Three dimensions of the loop nest are unrolled in practice, each corresponding to a named parallelism factor @MCL17:

$P_"in"$ (_input channel parallelism_) unrolls the $C_"in"$ loop, instantiating $P_"in"$ parallel @dsp-backed compute paths. Each path multiplies one input activation by one weight value and accumulates the result into a running partial sum.

$P_"out"$ (_output channel parallelism_) unrolls the $C_"out"$ loop, replicating the $P_"in"$ compute paths $P_"out"$ times. Each group of $P_"in"$ paths accumulates into a distinct output channel, with partial sums held in @alm registers until a full output position is complete and the result is emitted and buffered in on-chip memory.

$P_"spatial"$ (_spatial parallelism_) unrolls the $O_w$ dimension, reading $P_"spatial"$ pixel positions along a single input row in parallel, up to a maximum of $W_"in"$ (the full row width). The row dimension $O_h$ and all channel dimensions are still iterated.

@dsp usage scales directly with the product $P_"in" times P_"out" times P_"spatial"$, making @dsp availability the primary binding resource constraint on parallelism @MCL17. On-chip memory scales by the same factors, through a different mechanism: to sustain $P_"in" times P_"out"$ @mac:pl per clock cycle, the weight buffer must deliver $P_"in" times P_"out"$ distinct weight values simultaneously. This requires the weight @sram to be partitioned across independent M20K banks, one per compute path, so all values can be read in a single cycle without port conflicts @GZY19. Activation buffers must similarly provide $P_"in"$ independent reads per cycle. M20K block consumption therefore scales with the parallelism product and the tile dimensions, making it the secondary binding constraint after @dsp:pl @MCL17.

Throughput scales with the same product:

$
"throughput" prop P_"in" times P_"out" times P_"spatial"
$

The stages across the array are pipelined so that multiply, accumulate, and writeback operations on successive data overlap in time, sustaining one result per cycle at full utilisation. With $P_"spatial" = 1$ (the common case for $3 times 3$ kernels), the dominant tradeoff is between $P_"in"$ and $P_"out"$: for a fixed product, both consume the same number of @dsp:pl, but they differ in memory access pattern. $P_"out"$ replicates the weight and activation reads across more independent accumulator groups, while $P_"in"$ increases the number of weight values fetched per cycle from a single group. The energy implications of this asymmetry at fixed @dsp count are a primary research question in Chapter 5.

In the original @nada workflow, the specific $P_"in"$ and $P_"out"$ values for each layer are chosen by a CP-SAT-based planner subject to device resource constraints @KKS24 @KKS26. The solver's objective is throughput; it has no energy term. In this thesis, that planner infrastructure is omitted in favour of explicitly enumerating all feasible $(P_"in", P_"out", P_"spatial")$ tuples under the same resource constraints. Supplying the original planner with empirical energy data indexed by $(P_"in", P_"out")$, which this thesis provides, would enable energy-aware planning as a future extension.

=== On-Chip Memory and Tiling

When the full weight and activation tensors for a layer exceed available M20K capacity, the computation is *tiled*: each loop dimension is split into an outer loop over blocks (whose data resides in off-chip @dram) and an inner loop over elements within a block (which are buffered in M20K). Tile sizes are chosen to fit within the on-chip memory budget at the chosen parallelism factors. Since a @dram access costs orders of magnitude more energy per byte than an M20K read, the tiling strategy directly affects energy: larger tiles amortise the @dram access cost over more @mac operations before eviction @CKES16 @MCL17.

The order in which tiles are loaded and processed determines the *dataflow* of the accelerator — that is, which operand (weights, input activations, or output partial sums) is reused most across consecutive cycles, and therefore which memory bus carries the dominant bandwidth demand. In *@ws dataflow* @CKES16, a set of kernel weights is loaded into on-chip registers once and held fixed while input activations stream past, maximising weight reuse and minimising weight-buffer bandwidth. In *@os dataflow*, partial output sums are accumulated in on-chip registers while both weights and activations stream through, eliminating partial-sum writeback to @sram at the cost of higher bandwidth on both input streams. Other strategies such as row-stationary @CKES16 optimise reuse across all three operands simultaneously, at the cost of more complex control.

The original @nada framework uses a weight-stationary variant @KKS24, meaning weight tiles are loaded into M20K banks and held while all input activations for that tile are processed. This makes weight-buffer bandwidth the primary on-chip memory pressure and means @dram is accessed once per weight tile rather than once per output position. In the measurement setup used in this thesis, parameters and data are generated on-device and stored in on-chip memories, so external @dram traffic is largely absent; the tiling and dataflow patterns discussed here therefore serve as theoretical and architectural background for interpreting the observed on-chip resource tradeoffs.
