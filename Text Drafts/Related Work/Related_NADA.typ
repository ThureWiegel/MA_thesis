== NADA

=== Framework Position in the Literature

@KKS24 introduce NADA as a network-attached FPGA framework for CNN execution with explicit support for both training and inference paths. The framework has since been extended toward cluster-scale coordination and scheduling, with additional hardware-level optimisations that reduce memory pressure in constrained configurations. Together, these developments position NADA not as a single accelerator instance but as a generation-and-deployment ecosystem for parameterised hardware variants.

This distinction is decisive for the present thesis. The research question requires repeated generation and evaluation of many layer mappings under controlled conditions, which is only practical when the framework itself supports structured variation rather than one fixed implementation.

=== Workflow and Toolchain Characteristics

In the workflow described by @KKS24, the design flow follows a planning-to-deployment chain: feasible parallelism choices are identified, hardware is generated from parameterised SpinalHDL templates, and resulting designs are synthesised and executed on target devices. Subsequent extensions add distributed execution mechanisms and multi-device coordination for larger-scale usage.

Related infrastructure components from @Ste20 and @SS25 provide context for this stack, including orchestration and integration layers around generated hardware. In literature-review terms, NADA therefore combines two traditions: explicit hardware generation with transparent mapping semantics, and systems-level automation that makes repeated execution practical.

#figure(
	[NADA workflow figure placeholder: planning -> generation -> synthesis -> deployment -> measurement/feedback, annotated with @KKS24.],
	caption: [NADA workflow as reported in prior work, shown in the context of this thesis.]
) <fig-nada-workflow>

=== Implementation Properties Relevant to This Thesis

Three NADA properties are directly inherited into this thesis design. First, the explicit mapping parameters: $P_"in"$, $P_"out"$, and spatial parallelism factors are represented directly in the generation model and determine hardware resource consumption and data-movement patterns @KKS24. Second, the fp32 baseline datapath: floating-point operation is the default implementation regime, which constrains comparability to reduced-precision studies and places this thesis outside the INT8-dominant efficiency literature @KKS24. Third, the weight-stationary orientation: weights are held in on-chip block RAM while activations stream through, organising data movement around weight locality and thereby concentrating memory pressure on weight buffers @KKS24.

The framework additionally supports a center-masking mode, referred to as center-skipping, which omits the multiply-accumulate for the center pixel of a depthwise convolution kernel. Because the center pixel contribution reduces to near-identity weighting in many trained networks, this omission reduces M20K pressure and enables configurations that would otherwise exceed block-RAM constraints. This parameter is available as a hardware generation option and is included as a variable in the configuration sweep described in the Methodology chapter.

Because these assumptions are inherited rather than redefined, they function as controlled boundary conditions for the empirical analysis conducted here. Conclusions are correspondingly scoped to fp32, weight-stationary, SpinalHDL-generated configurations on supported Intel FPGA platforms.

=== Planner Objective and Energy-Related Limitation

@KKS24 describe a throughput-oriented planning objective that uses a CP-SAT solver under resource constraints. This objective is appropriate for performance-centric deployment but leaves one gap unresolved: it does not use measured energy as an optimisation term. Consequently, mappings with similar throughput potential may be selected without distinguishing possible energy differences arising from factor-split asymmetry or dataflow-induced switching variation.

This limitation creates a clear interface for the present thesis contribution: provide empirical energy evidence in a form that can be indexed by mapping parameters and used by future planner extensions.

=== Relation to the Present Thesis

The present work sits as a methodological extension within the NADA lineage. The throughput-oriented CP-SAT planner @KKS24 selects configurations without an empirical energy term; this thesis provides the energy-indexed layer-level dataset that a future energy-aware planning objective would require. Execution infrastructure, hardware generation parameters, and the deployment chain are reused directly, while measurement automation and systematic configuration coverage are added. Specifically, the full-factorial sweep over feasible $(P_"in", P_"out", P_"spatial")$ tuples and skipcenter variants is new, as is the CI/CD-integrated pipeline that makes such sweeps reproducible across both target platforms. Claims in this thesis are correspondingly scoped to the mappings and assumptions expressible in the inherited NADA implementation.
