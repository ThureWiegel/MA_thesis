= Related work

== CNN Execution and Acceleration

As established in @sec-cnn and @sec-hardware-mapping, the computational structure of a @cnn maps to a highly regular nested loop dominated by @mac operations. The primary energy cost, however, arises not from the arithmetic itself but from the movement of data needed to feed the compute units. Loading a weight value from @dram costs orders of magnitude more energy than performing the multiply-accumulate on it @Hor14 @Sze17 @AN04, and even reading from on-chip @sram is substantially more expensive than the operation it enables. In practice, the binding constraint is therefore not arithmetic-unit availability, but memory bandwidth and data reuse.

On general-purpose CPUs, this bottleneck is compounded by limited exploitation of loop-level parallelism. The core mismatch is between the regular, repeating multiply-accumulate operations dominant in @cnn workloads and CPU microarchitectures optimised for more irregular control flow @Sze17. Even with cache and compiler optimisations, intermediate activation tensors in modern networks frequently exceed on-chip cache capacity, forcing off-chip memory traffic and making bandwidth the practical bottleneck before peak arithmetic throughput is reached. The remainder of this section examines how prior work addresses these two constraints: high memory-movement energy and insufficient exploitation of available data-parallelism.

=== Software-Level and Algorithmic Optimisations

The first class of acceleration techniques keeps the hardware platform fixed and restructures how computation is expressed. Carefully tuned library primitives using @simd units, tile-based scheduling, and cache-blocking can improve utilisation by orders of magnitude over naive loop nests on the same hardware @Che14. GPUs made this practical at scale: their @simt execution model maps naturally onto convolution parallelism, and the combination of high memory bandwidth with thousands of execution units has made @gpu:pl the dominant @dnn training platform.
A complementary library-level technique is operator fusion. Adjacent operations that would otherwise execute as separate kernel launches (for example convolution, batch normalisation, and activation) each write intermediate tensors to and from global memory. Fusing them into a single kernel eliminates these round trips, and the bandwidth savings from fusion can exceed the arithmetic cost of the fused operations @Sze17.
Algorithmic reformulations target @mac count directly while still keeping the platform fixed. Im2col transforms convolution into matrix multiplication, enabling reuse of highly optimised GEMM kernels @CPS06. Winograd and FFT-based convolution reduce arithmetic cost for small kernels, at the expense of additional pre- and post-transformation steps @APSB18. These approaches can improve throughput within a fixed hardware budget, but they leave the core memory-access problem largely unchanged.

Architectural model compression takes a different approach: reducing the computation required by redesigning the network structure itself. @HZRS16b introduce depthwise separable convolutions in MobileNet, factorising a standard $3 times 3$ convolution into a per-channel spatial filter (depthwise) followed by a $1 times 1$ pointwise mixer. For a $3 times 3$ kernel this reduces @mac count by roughly eight to nine times while preserving dense, regular computation with no sparsity @HZRS16b @San18. Because the resulting operations remain structurally identical to standard convolutions, depthwise separable layers are straightforwardly implementable on any hardware accelerator. Low-rank factorisation applies a similar principle at matrix level: one large weight matrix is approximated by the product of two smaller matrices executed sequentially, reducing both parameter count and per-layer computation without introducing sparsity @LGW21 @Sze17. The tradeoff is sensitivity of model accuracy to how aggressive the approximation is, together with added structural complexity across layer types.

Model-level compression through precision reduction and weight removal addresses the memory bottleneck more directly. Quantisation to INT8 or lower precision @APSB18 reduces weight and activation tensor size (INT8 occupies one quarter the storage of fp32), cutting the bandwidth required to feed compute units and the energy cost of every memory access. Pruning @LGW21 removes near-zero weights, reducing both @mac count and weight-tensor size, though irregular sparsity patterns can worsen memory access locality and undermine hardware utilisation, meaning @mac reduction does not automatically translate into energy reduction. Knowledge distillation offers a third compression path: a larger teacher network supervises training of a smaller student, compressing the learned representation without changing the student's execution format or introducing sparsity @LGW21. Collectively these techniques are widely reported in high-efficiency inference literature and define a comparability boundary for this thesis. Accordingly, comparisons in this thesis are scoped to dense, fp32 implementations. Reported gains from reduced-precision or sparsity-focused designs are therefore outside the scope of direct comparison in this thesis.

=== Hardware Acceleration

Dedicated hardware acceleration is another strategy used for @cnn optimisation: instead of only reformulating computation, it redesigns the execution substrate itself to co-optimise compute and data movement. The most influential fixed-function structure is the systolic array, which forms the core of Google's @tpu @Jou17. A systolic array arranges @mac units in a two-dimensional grid and passes weight and activation values in orthogonal waves: each unit receives new operands every cycle from its neighbours without accessing a shared memory bus. Data flows through the grid and is consumed as it passes, eliminating the repeated global-memory fetches that limit general-purpose processors. The first-generation TPU, built around a $256 times 256$ matrix of 8-bit @mac units delivering 92 TOPS peak throughput, achieves 15 to 30 $times$ better throughput and 30 to 80 $times$ better TOPS/Watt than contemporary K80 GPUs and Haswell CPUs across production inference workloads @Jou17. The cost is inflexibility: dataflow pattern, precision, and on-chip memory layout are all determined at fabrication time and cannot be changed afterward.

Sparse acceleration extends the fixed-function approach to exploit network sparsity directly in hardware. Modern GPU architectures such as NVIDIA Ampere include sparse tensor cores that can skip zero-valued operands at the @alu level. In the supported 2:4 pattern, each block of four weights contains two non-zero values and two zeros, so the hardware can skip roughly half of the multiply operations and achieve up to 2 $times$ throughput in matching workloads @HLL22. This brings hardware sparsity support into mainstream deployment platforms but couples hardware efficiency to the specific sparsity pattern enforced during training. FPGA implementations have also explored sparsity exploitation, though irregular sparsity patterns remain challenging for memory-access efficiency on any platform @APSB18.

Streaming dataflow architectures take a fundamentally different approach, particularly relevant to FPGAs. Rather than a single configurable engine that processes one layer at a time, the entire network is unrolled into a hardware pipeline: each layer becomes a dedicated stage and data flows from input to output without touching external memory between stages. The FINN framework exemplifies this approach, achieving very high throughput at ultra-low precision where each stage is compact enough to fit the full pipeline on a single device @Umu17 @Umu18. The constraint is structural rigidity as the pipeline is specific to one network at synthesis time, making it impractical for configuration sweeps, training-mode execution, or any deployment that requires hardware flexibility.

FPGAs occupy a distinct point in this accelerator space, supporting both the systolic-array-style compute engine and the streaming pipeline model while adding reconfigurability across compilation runs. The structural cost of this reconfigurability at 90 nm is substantial: FPGAs require on average 40 $times$ more silicon area than an equivalent standard-cell @asic, run at roughly 3 to 4 $times$ lower clock frequency, and consume approximately 12 $times$ more dynamic power, though exploiting hard blocks such as dedicated multipliers and block memories reduces the area penalty to as little as 21 $times$ @KR06. Despite this gap, FPGAs can offer superior energy efficiency (Ops/Watt) over GPUs for @dnn workloads and can, for certain network types, exceed GPU throughput outright @NVSM17. The FPGA accelerator literature is reviewed in detail in the following section.

=== Platform Tradeoffs and Thesis Scope

Across platform classes, the literature presents a consistent tradeoff: software flexibility and ecosystem maturity favour @gpu:pl, peak efficiency per watt favours @asic:pl and @tpu:pl, and reconfigurability with moderate efficiency favours @fpga:pl @Sze17 @HLL22 @NVSM17. Reporting discipline is an additional concern. @Red20 cautions that direct numerical comparison across publications is frequently invalid unless workload scope, precision regime, and measurement boundaries are fully aligned. 

The present thesis does not attempt to establish a universal cross-platform efficiency ranking. It is an energy-focused, mapping-level characterisation study conducted at fp32 under controlled and reproducible conditions, using the @fpga platform specifically because its reconfigurability enables the systematic parameter variation described in @sec-hardware-mapping. Direct numerical comparisons to prior work are therefore valid only for studies with closely matched precision, mapping assumptions, and measurement boundaries. The specific gaps in the existing literature that this scope addresses, and the contributions that follow from them, are identified in @sec-research-gap.

// #figure(
// 	[Conceptual positioning diagram placeholder: place CPU, GPU, ASIC/TPU, and FPGA on a flexibility-efficiency axis; annotate software/algorithmic and hardware acceleration as distinct layers; mark the thesis operating region (fp32, mapping-level exploration, FPGA).],
// 	caption: [Positioning of this thesis within the broader CNN execution and acceleration design space.]
// ) <fig-cnn-acc-positioning>








== FPGA Accelerators <sec-fpga-acc>

The body of work on @fpga\-based @cnn acceleration is both broad and technically mature, spanning mapping theory, hardware generation toolflows, and empirical performance studies. Across design approaches, dataflow strategies, parallelism selection, and toolflow choices, a consistent limitation emerges: systematic layer-level energy characterisation under controlled conditions remains uncommon, and energy is only rarely treated as the primary optimisation objective @APSB18 @VKB18.

=== Evolution of FPGA CNN Acceleration

Early @fpga @cnn designs formalised loop unrolling and tiling under resource constraints and demonstrated scaling near roofline limits using analytical throughput models @ZLS15. From this line of work, @dsp utilisation, memory bandwidth bounds, and loop tiling became the core analytical concepts for evaluating @fpga mapping efficiency. Complete on-device inference pipelines proved practical within tight embedded resource budgets @QWY16, and OpenCL-based design entry extended this to broader deployments without sacrificing throughput-oriented mapping strategies @SCD16.

Framework-level automation has since become the dominant design paradigm, encompassing @hls and compiler-oriented flows @Dur18 @VKB18 as well as streaming architectures targeting ultra-low-precision inference @Umu17 @Umu18. Across these approaches, reported improvements consistently arise from the same core optimisation dimensions: parallelism selection, memory tiling, and precision reduction @APSB18 @VKB18. The design space is well explored in throughput terms; it is less well explored in energy terms.

=== Dataflow and Memory Movement

Dataflow-centric analysis is central to understanding @fpga @cnn accelerator behaviour because arithmetic cost alone does not determine performance or energy usage. Weight-stationary, output-stationary, and row-stationary dataflow strategies are distinguished by which operand is held in registers across computation steps and which is streamed @CKES16 @CKES17. Memory movement consistently dominates energy in practical implementations: data reuse strategy determines energy far more than peak multiply-accumulate throughput @Sze17 @GZY19. Accessing data from the register file costs one to two orders of magnitude less energy than a DRAM access, and the choice of dataflow alone produces a 1.4 to 2.5 times difference in total energy across otherwise equivalent configurations @Sze17.

For @fpga implementations specifically, this analysis is directly relevant because on-chip memory banking and interconnect constraints interact with the chosen dataflow in ways that affect both achievable clock frequency and power consumption @MCL17 @Sze17. The weight-stationary orientation inherited from the @nada framework @KKS24, where weight tiles are held in M20K block @sram while activations stream, is one concrete instantiation of this design space. Understanding the energy consequences of operating within it is precisely what motivates the measurement work in this thesis, and it is why mapping and dataflow side effects are treated as first-class experimental variables rather than incidental implementation details.

=== Parallelism Selection

Parallelism factor selection is consistently framed across the @fpga @cnn literature as a throughput optimisation problem subject to resource feasibility: unrolling factors and replication depth are chosen to maximise throughput or minimise latency while satisfying @dsp count and on-chip memory limits @ZLS15 @SCD16 @MCL17. Under this framing, two configurations with the same compute product $P_"in" times P_"out"$ are treated as functionally equivalent, consuming identical hardware resources and delivering identical theoretical throughput.

The present thesis departs from this framing. Configurations that share the same compute product differ in how they access weight and activation memory: a high-$P_"out"$, low-$P_"in"$ split replicates the weight fetch path across more output channels, while a high-$P_"in"$, low-$P_"out"$ split increases the number of weight values read per cycle from a single accumulator group. These differences in memory access pattern produce different switching activity and different on-chip data movement, which can translate into measurable energy differences even when throughput is held constant @AN04 @Sze17. This asymmetry has not been systematically isolated in prior layer-level @fpga literature @APSB18 @GZY19 @VKB18, and isolating it is one of the primary empirical contributions of this work.

=== HLS Flows and Explicit Hardware Generation

The broader toolflow literature presents a clear productivity-control tradeoff. @hls and OpenCL flows @SCD16 @Dur18 @VKB18 reduce implementation effort and improve portability by generating @rtl from higher-level descriptions, but low-level placement and timing behaviour can become less transparent for tightly constrained designs, and energy profiling at the mapping level requires access to structural details that high-level abstractions can obscure. Explicit parameterised generation, as in the @nada/SpinalHDL approach @KKS24 @SS25, offers stronger structural control and clearer mapping semantics at the cost of higher initial development overhead. For a controlled measurement study in which exact hardware structures are being evaluated, this level of transparency is a prerequisite.


Across these studies a consistent pattern emerges: throughput in GOP/s is treated as the primary performance metric, energy is reported as a secondary criteria when it is reported at all, and systematic layer-level measurement under controlled conditions remains rare @APSB18 @VKB18 @Red20. The specific gaps that follow from this pattern, and the contributions this thesis makes in response, are identified in @sec-research-gap.











== NADA <sec-nada>

@nada (Network Attached Deep Learning Accelerator) is a hardware/software co-design framework for training @dnn:pl on Ethernet-connected @fpga clusters using layer parallelism @KKS24. In this approach, each neural network layer is mapped to a dedicated hardware instance, which is placed on a specific @fpga device within the cluster. During execution, feature maps and gradients are streamed between these layer instances in a pipelined fashion, enabling overlap of computation and communication across forward and backward passes.

A constraint-based planner (CP-SAT) determines layer-to-device mappings and associated parallelism parameters by maximising throughput subject to resource constraints, including @dsp availability, on-chip memory capacity, @dram bandwidth, and inter-device network bandwidth @KKS24. From a high-level model and cluster specification, the framework generates synthesizable @rtl using parameterised SpinalHDL templates and produces per-device configuration bitstreams. Evaluated on MobileNetV2 training across a cluster of six Intel Arria~10 @fpga:pl devices, the approach achieves lower absolute throughput than GPU-based baselines but substantially higher utilisation of theoretical peak throughput: approximately 35.9% on @fpga:pl versus 8.3% on GPUs @KKS24.

This parameterised generation model is central to the present thesis. Systematic energy characterisation across a large design space requires repeated synthesis and measurement of many hardware variants, which is only feasible when the framework exposes relevant architectural parameters rather than fixing a single implementation.

=== Workflow and Toolchain Characteristics

The NADA tool flow consists of four main stages: planning, generation, synthesis, and deployment (see @fig-nada-workflow). First, the planner consumes the neural network graph together with device and interconnect constraints and solves a CP-SAT formulation to determine feasible layer placements and parallelism configurations that maximise throughput @KKS24. Second, these decisions parameterise a set of SpinalHDL templates to generate per-device @rtl along with configuration metadata describing inter-layer and inter-device connectivity. Third, the generated designs are synthesised using vendor toolchains to produce FPGA-specific bitstreams. Fourth, deployment assigns these bitstreams to the target @fpga nodes and orchestrates execution, during which forward and backward data streams are exchanged over network-attached interfaces. Execution proceeds as a tightly coupled pipeline across devices, with explicit synchronisation between training steps.

The hardware infrastructure underlying this flow was originally developed in @Ste20, which provides the low-level accelerator shell (a @cci, a high-speed data bus, and a 40~Gb/s RoCEv2/UDP network interface) that @nada builds on for inter-device communication @KKS24. A subsequent open-source generalisation of the framework, TESSERA, formalises this infrastructure into a reusable SpinalHDL library with a hardware abstraction layer supporting multiple device families and an explicit RoCEv2 network stack @SS25.

#figure(
	[NADA workflow figure placeholder: planning -> generation -> synthesis -> deployment -> measurement/feedback, annotated with @KKS24.],
	caption: [The @nada workflow as described in @KKS24.]
) <fig-nada-workflow>

=== Implementation Properties

Three properties of the NADA framework are directly inherited in this thesis. First, the explicit exposure of parallelism parameters $P_"in"$, $P_"out"$, and $P_"spatial"$ in the generation model. These parameters control the degree of input-channel, output-channel, and spatial parallelism, as described in @sec-parallelism-dims, and therefore directly influence both resource utilisation and data movement characteristics @KKS24.

Second, the default datapath uses fp32 arithmetic. While this simplifies numerical consistency and aligns with the reference implementation in @KKS24, it limits comparability with reduced-precision accelerators and places the present work outside the INT8-optimised efficiency domain.

Third, the generated layer implementations follow a predominantly weight-stationary dataflow, in which weights are retained on-chip where possible while activations are streamed through the compute pipeline @KKS24. In the single-layer measurement setup used in this thesis, parameters and input data are generated on device, so the main consequence is not reduced inter-device or external-memory transfer but a redistribution of on-chip memory pressure, particularly in block RAM allocation and access bandwidth.

In addition, the @nada framework supports an optional center-masking optimisation ("center-skipping") for $3 times 3$ convolution kernels @KKS24. In this mode, the multiply-accumulate operation corresponding to the central kernel element is omitted. This reduces resource utilisation, particularly block RAM and arithmetic units, and may enable otherwise infeasible configurations to fit on the target @fpga. However, the applicability of this optimisation depends on model characteristics and is treated as a special configurable hardware operating-mode in this thesis.

=== Planner Objective and Energy-Related Limitation

The CP-SAT planner in @nada is explicitly throughput-oriented: feasible configurations are evaluated based on estimated throughput under the given resource and bandwidth constraints, without incorporating an energy-related objective term @KKS24. As a result, multiple configurations with equivalent compute throughput may be considered interchangeable by the planner, even if they differ significantly in their memory access behaviour and therefore in their actual energy consumption.

This limitation exposes a gap between performance-oriented mapping and energy-efficient execution, particularly in @fpga-based systems where memory and data movement costs are dominant.

=== Relation to the Present Thesis

Building on this limitation, this thesis provides energy measurements indexed by layer-level mapping parameters, forming a dataset that can support future energy-aware optimisation strategies.

Implementation-level specifics and reuse of existing @nada infrastructure are detailed in @sec-framework, while the measurement protocol, sweep design, and evaluation procedure are specified in @methodology. In particular, the study contributes a reproducible full-factorial sweep over feasible $(P_"in", P_"out", P_"spatial")$ combinations, including center-skipping and related operating modes, and reports results scoped to configurations expressible within the inherited @nada framework.










== Energy Characterization of FPGA Accelerators

Energy measurement for @fpga accelerators draws on both analytical models and board-level empirical methods, each with distinct scope and limitations. How prior work characterises energy, what is measured, at what granularity, and under what instrumentation conditions, determines what conclusions can be drawn about mapping decisions and what can be compared across studies.

=== Analytical and Empirical Approaches

The dominant analytical model for @fpga power estimation is the switching-capacitance model, in which dynamic power consumption is proportional to the toggle rate of logic and routing nodes @AN04. This model provides the theoretical basis for activity-aware optimisation: configurations that minimise switching activity per useful operation reduce dynamic power. In practice, however, activity factors are not known until after place-and-route, and routing power, which can constitute a significant fraction of total dynamic power on @fpga:pl, cannot be predicted reliably from structural descriptions alone @SKH02 @Int12. Vendor estimation tools operate on post-synthesis or post-route netlists and incorporate activity propagation, but their accuracy degrades when switching profiles depart from default assumptions, which occurs readily when parallelism factors or memory access patterns change across configurations.

The underlying cost asymmetry that makes data movement the dominant energy concern is well established. A 32-bit floating-point multiply consumes approximately 3.7~pJ in 45~nm CMOS, while a single @dram access costs on the order of 1300 to 2600~pJ @Hor14. This gap of two to three orders of magnitude between arithmetic and external memory access means that even modest differences in how data is staged and reused across the memory hierarchy can dominate total energy consumption. Cross-layer dataflow optimisations illustrate this quantitatively: fusing the processing of adjacent convolution layers to keep intermediate feature maps on-chip reduces off-chip data transfer by up to 95% for equivalent computational workloads @ACFM16. The energy implications of such a reduction are substantial, yet the measurement literature typically reports the transfer reduction itself rather than the resulting energy difference per configuration.

These constraints mean that analytical prediction alone is insufficient for comparing configurations that differ only in mapping parameters. Two implementations with the same computational structure but different $P_"in"$ and $P_"out"$ splits will have different routing topology, different block @sram access patterns, and different net toggle rates. Predicting the resulting power difference from first principles requires a post-route simulation that largely reproduces the cost of physical measurement. Board-level empirical measurement is therefore the appropriate method for systematic, configuration-level energy comparison.

=== Reporting Granularity in Prior Studies

Published @fpga @cnn studies predominantly report throughput-normalised aggregate efficiency metrics, including GOPS/W, TOPS/W, and FPS/W, evaluated at full-network scale @NVSM17 @GZY19 @APSB18. This reporting level is suitable for platform-level comparison, but it combines the effects of multiple layer types, dataflows, and operating points into a single value. As a result, the contribution of individual mapping parameters to energy cannot be directly identified from these aggregate results.

Evidence for this reporting pattern is consistent across different study types. A pipelined cluster inference design reports network-level efficiency without per-layer or per-mapping energy decomposition @ZWS16. Design-space exploration over tiling and dataflow choices is commonly formulated with throughput and resource utilisation objectives, while energy is not included in the optimisation cost function @MCL17. Survey and synthesis sources reach the same methodological boundary: they provide strong architecture-level evidence but limited direct evidence for selecting layer-level parallelism parameters under an explicit energy objective @VKB18 @GZY19.

=== Instrumentation and Comparability

Measurement boundaries vary substantially across @fpga power studies. Some works measure only core supply rails while others include board-level regulators and auxiliary subsystems. Idle power subtraction practice, thermal conditioning, and workload duration all differ across studies @Red20 @Int12. Published power figures are therefore not directly comparable unless instrumentation scope, precision regime, and workload definition are aligned on the same hardware platform.

For @fpga accelerators specifically, this comparability problem extends beyond instrumentation. Synthesis options, place-and-route tool version, clock frequency target, and operating temperature all affect switching profiles independently of the hardware design intent. Two studies reporting power for nominally identical convolution configurations can produce substantially different results if any of these conditions differ. Systematic comparison across studies is therefore unreliable as the primary source of evidence for fine-grained mapping choices, and a unified internal measurement protocol applied consistently across all configurations under study is more informative than selective comparison to heterogeneous external reports.

=== Training-Mode Energy

The overwhelming majority of published @fpga @cnn accelerators target inference, and energy characterisation reflects this: backward pass and weight update costs are almost entirely absent from the measurement literature @APSB18 @Umu17 @Dur18 @ZWS16 @ACFM16. Training involves substantially different memory access patterns from inference. The backward pass requires reading both weights and stored forward activations, performing gradient computations across the full layer depth, and writing gradient accumulations to memory. Given the two to three orders of magnitude cost disparity between arithmetic and memory access @Hor14, these additional memory operations are likely to contribute a disproportionate share of training energy relative to the forward pass alone. Their energy contribution cannot be extrapolated from inference measurements.

Configuration sensitivity in training energy is supported by evidence from adjacent @gpu settings, where training energy varies substantially across configurations even when throughput is held approximately constant, with suboptimal setups consuming measurably more energy per sample than well-tuned ones @GZL24. For frameworks targeting @fpga training clusters, as @nada does, inference-only characterisation is structurally insufficient. A measurement study covering the @nada deployment model must include all three computational passes, forward, backward, and update, to provide characterisation data that is actionable for the energy-aware planning problem this thesis addresses.










== Research Gap <sec-research-gap>

The preceding sections establish that @fpga @cnn acceleration is a technically mature field with strong results in throughput scaling, dataflow optimisation, and framework automation. At the same time, they reveal a consistent asymmetry between the objectives that guide design decisions and the evidence available to evaluate their energy consequences. Four specific gaps emerge from this review.

First, existing evaluations rarely report broad sweeps over feasible $(P_"in", P_"out", P_"spatial")$ combinations on realistic layer sets under a single controlled protocol. Aggregate efficiency metrics at full-network scale remain the dominant reporting level (@sec-fpga-acc), making it difficult to determine whether two throughput-similar configurations are also energy-similar.

Second, parallelism factor selection is consistently framed as a throughput optimisation problem in which alternative splits at the same compute product are treated as equivalent @ZLS15 @SCD16 @MCL17. As argued in @sec-fpga-acc, these splits differ in memory access pattern, routing topology, and switching activity, yet their energy implications have not been systematically isolated in prior @fpga layer-level work @APSB18 @GZY19 @VKB18.

Third, inference dominates reported evaluations. Training-mode execution introduces fundamentally different data movement, and the cost disparity between arithmetic and memory access means these differences cannot be extrapolated from inference measurements @Hor14 @GZL24. Equivalent @fpga layer-level training evidence remains limited @APSB18 @Umu17 @Dur18.

Fourth, heterogeneous instrumentation boundaries across studies make cross-publication comparison unreliable for fine-grained mapping choices @Red20 @Int12. A CI/CD-integrated pipeline applying a uniform protocol across all configurations under study is still uncommon in the cited literature @VKB18 @Red20.

=== Thesis Contributions

@tab-gap-contribution-map maps each identified gap to the corresponding contribution of this thesis.

#figure(
	table(
		columns: 2,
		align: (left, left),
		table.header(
			[*Gap*], [*Thesis contribution*]
		),
		[Layer-level granularity missing from most FPGA CNN studies @APSB18 @GZY19], [Systematic sweep over feasible $(P_"in", P_"out", P_"spatial")$ tuples at layer level],
		[Energy impact of parallelism asymmetry not isolated @ZLS15 @SCD16 @MCL17], [Empirical comparison of factor splits at fixed compute product under controlled fp32 conditions],
		[Training-mode FPGA energy evidence limited @GZL24 @APSB18 @Umu17], [Characterisation in both inference and training execution modes],
		[No reproducible, large-scale measurement pipeline @VKB18 @Red20], [CI/CD-integrated pipeline: automated generation, synthesis, deployment, and measurement across all variants],
	),
	caption: [Identified gaps and corresponding thesis contributions.]
) <tab-gap-contribution-map>

Accordingly, this thesis contributes an fp32, energy-indexed configuration dataset derived from automated layer-level measurements on two Intel FPGA platforms, implemented as an extension of the @nada generation-and-execution pipeline @KKS24. The dataset covers both inference and training execution modes, spans a systematic range of parallelism configurations per layer, and is produced under a single measurement protocol that ensures internal comparability across all reported results.



