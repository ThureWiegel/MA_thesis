== NADA <sec-nada>

@nada (Network Attached Deep Learning Accelerator) is a hardware/software co-design framework for training @dnn:pl on Ethernet-connected @fpga clusters using layer parallelism @KKS24. In this approach, each neural network layer is mapped to a dedicated hardware instance, which is placed on a specific @fpga device within the cluster. During execution, feature maps and gradients are streamed between these layer instances in a pipelined fashion, enabling overlap of computation and communication across forward and backward passes.

A constraint-based planner (CP-SAT) determines layer-to-device mappings and associated parallelism parameters by maximising throughput subject to resource constraints, including @dsp availability, on-chip memory capacity, @dram bandwidth, and inter-device network bandwidth @KKS24. From a high-level model and cluster specification, the framework generates synthesizable @rtl using parameterised SpinalHDL templates and produces per-device configuration bitstreams. Evaluated on MobileNetV2 training across a cluster of six Intel Arria~10 @fpga:pl devices, the approach achieves lower absolute throughput than GPU-based baselines but substantially higher utilisation of theoretical peak throughput: approximately 35.9% on @fpga:pl versus 8.3% on GPUs @KKS24.

This parameterised generation model is central to the present thesis. Systematic energy characterisation across a large design space requires repeated synthesis and measurement of many hardware variants, which is only feasible when the framework exposes relevant architectural parameters rather than fixing a single implementation.

=== Workflow and Toolchain Characteristics

The @nada tool flow consists of four main stages: planning, implementation (generation), building (synthesis), and training (deployment). An overview over the entire @nada workflow is shown in @fig-nada-workflow. First, the planner consumes the neural network graph together with device and interconnect constraints and solves a CP-SAT formulation to determine feasible layer placements and parallelism configurations that maximise throughput @KKS24. Second, these decisions parameterise a set of SpinalHDL templates to generate per-device @rtl along with configuration metadata describing inter-layer and inter-device connectivity. Third, the generated designs are synthesised using vendor toolchains to produce FPGA-specific bitstreams. Fourth, deployment assigns these bitstreams to the target @fpga nodes and orchestrates execution, during which forward and backward data streams are exchanged over network-attached interfaces. Execution proceeds as a tightly coupled pipeline across devices, with explicit synchronisation between training steps.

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