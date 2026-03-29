== FPGA Accelerators

The body of work on FPGA-based @cnn acceleration is both broad and technically mature, spanning mapping theory, hardware generation toolflows, and empirical performance studies. Across design approaches, dataflow strategies, parallelism selection, and toolflow choices, a consistent limitation emerges: systematic layer-level energy characterisation under controlled conditions remains uncommon, and energy is only rarely treated as the primary optimisation objective @APSB18 @VKB18.

=== Evolution of FPGA CNN Acceleration

Early FPGA CNN designs formalised loop unrolling and tiling under resource constraints and demonstrated scaling near roofline limits using analytical throughput models @ZLS15. DSP utilisation, memory bandwidth bounds, and loop tiling emerged as the primary vocabulary for reasoning about FPGA mapping efficiency. Complete on-device inference pipelines proved practical within tight embedded resource budgets @QWY16, and OpenCL-based design entry extended this to broader deployments without sacrificing throughput-oriented mapping strategies @SCD16.

Framework-level automation has since become the dominant design paradigm. @hls and compiler-oriented flows generate accelerator variants from higher-level descriptions, improving development speed at the cost of fine-grained hardware control @Dur18 @VKB18. Streaming-centric frameworks built around explicit dataflow templates achieve very high throughput for ultra-low-precision networks by unrolling the full network into a fixed hardware pipeline @Umu17 @Umu18. Across these approaches, reported gains consistently derive from the same core levers: parallelism selection, memory tiling, and precision reduction @APSB18 @VKB18. The design space is well explored in throughput terms; it is less well explored in energy terms.

=== Dataflow and Memory Movement

Dataflow-centric analysis is central to understanding FPGA CNN accelerator behaviour because arithmetic cost alone does not determine performance or energy. Weight-stationary, output-stationary, and row-stationary dataflow strategies are distinguished by which operand is held in registers across computation steps and which is streamed @CKES16 @CKES17. Memory movement consistently dominates energy in practical implementations: data reuse strategy determines energy far more than peak multiply-accumulate throughput @Sze17.

For @fpga implementations specifically, this analysis is directly relevant because on-chip memory banking and interconnect constraints interact with the chosen dataflow in ways that affect both achievable clock frequency and power consumption @MCL17 @Sze17. The weight-stationary orientation inherited from the NADA framework @KKS24, where weight tiles are held in M20K block RAM while activations stream, is one concrete instantiation of this design space. Understanding the energy consequences of operating within it is precisely what motivates the measurement work in this thesis, and it is why mapping and dataflow side effects are treated as first-class experimental variables rather than incidental implementation details.

=== Parallelism Selection

Parallelism factor selection is consistently framed across the @fpga @cnn literature as a throughput optimisation problem subject to resource feasibility: unrolling factors and replication depth are chosen to maximise GOPS or minimise latency while satisfying DSP count and on-chip memory limits @ZLS15 @SCD16 @MCL17. Under this framing, two configurations with the same compute product $P_"in" times P_"out"$ are treated as functionally equivalent, consuming identical hardware resources and delivering identical theoretical throughput.

The present thesis departs from this framing. Configurations that share the same compute product differ in how they access weight and activation memory: a high-$P_"out"$, low-$P_"in"$ split replicates the weight fetch path across more output channels, while a high-$P_"in"$, low-$P_"out"$ split increases the number of weight values read per cycle from a single accumulator group. These differences in memory access pattern produce different switching activity and different on-chip data movement, which can translate into measurable energy differences even when throughput is held constant @AN04 @Sze17. This asymmetry has not been systematically isolated in prior layer-level FPGA literature @APSB18 @GZY19 @VKB18, and isolating it is one of the primary empirical contributions of this work.

=== HLS Flows and Explicit Hardware Generation

The broader toolflow literature presents a clear productivity-control tradeoff. HLS and OpenCL flows @SCD16 @Dur18 @VKB18 reduce implementation effort and improve portability by generating RTL from higher-level descriptions, but low-level placement and timing behaviour can become less transparent for tightly constrained designs, and energy profiling at the mapping level requires access to structural details that high-level abstractions can obscure. Explicit parameterised generation, as in the NADA/SpinalHDL approach @KKS24 @SS25, offers stronger structural control and clearer mapping semantics at the cost of higher initial development overhead. For a controlled measurement study in which the researcher needs to know exactly which hardware structure is being evaluated and why, this level of transparency is a prerequisite rather than a preference.

=== Comparative Synthesis

#figure(
	table(
		columns: 4,
		align: (left, left, left, left),
		table.header(
			[*Work*], [*Precision*], [*Optimisation objective*], [*Gap relative to this thesis*]
		),
		[@ZLS15], [Fixed-/reduced-precision], [Maximise throughput under DSP and bandwidth constraints], [Parallelism split treated as throughput variable, not energy variable],
		[@QWY16], [Dynamic fixed-point], [Feasible embedded deployment under tight resource budget], [Inference-centric; quantisation-dependent comparability],
		[@SCD16], [Reduced precision], [Throughput maximisation via analytical resource model], [Layer-level energy isolation across factor tuples not performed],
		[@Umu17 @Umu18], [Binary/ultra-low precision], [Maximise streaming efficiency for quantised networks], [Not transferable to fp32 training-capable datapaths],
		[@Dur18 @VKB18], [Mixed, often quantised], [Design productivity and automation across toolflows], [No unified empirical energy protocol across configurations],
	),
	caption: [Representative FPGA CNN studies: precision regime, optimisation objective, and gap relative to this thesis.]
) <tab-fpga-literature-synthesis>

The pattern across these studies is consistent. Inference-only evaluation is dominant @APSB18 @Umu17 @Dur18, most operating points involve reduced precision @APSB18 @GZY19, and measurements are rarely structured as systematic layer-level sweeps under a single controlled protocol @VKB18 @Red20. No reviewed study directly isolates the energy consequences of parallelism factor splits as a primary research question @APSB18 @GZY19 @VKB18. These three absences jointly define the space into which the present thesis contributes: fp32, layer-level, training-and-inference, energy-indexed characterisation under a reproducible automated protocol.
