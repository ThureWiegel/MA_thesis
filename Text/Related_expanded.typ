= Related Work

== CNN Accelerators
// ~1-2 pages
- acceleration landscape — why general-purpose CPUs are insufficient for CNN inference and training, move toward dedicated hardware
- platform comparison — GPU (parallelism, high bandwidth, high power), NPU (fixed function, efficient), ASIC (maximum efficiency, no flexibility), FPGA (reconfigurable, middle ground)
- key tradeoffs — flexibility vs efficiency, development cost vs performance, the niche FPGAs occupy
- optimization strategies common across platforms — quantization, pruning, operator fusion, brief mention as context for FPGA-specific strategies

== FPGA Accelerators
// ~3-4 pages
- current state of FPGA CNN acceleration — where the field stands, key milestones (Eyeriss, FINN, hls4ml as reference points)
- dataflow architectures — weight stationary, output stationary, row stationary implementations on FPGAs, how dataflow choice affects resource usage and energy
- optimization techniques — loop unrolling, pipelining, memory tiling, quantization for FPGAs specifically
- parallelism strategies in existing work — how prior accelerators handle P_in, P_out, spatial parallelism, what is known about parallelism tradeoffs (sets up research gap)
- comparison to GPUs — throughput per watt, latency, reconfigurability tradeoffs
- limitations and challenges — scaling to large models, memory bandwidth bottlenecks, synthesis time, lack of standardized benchmarking

== NADA
// ~2-3 pages
- purpose and goal — network-attached accelerator framework, what problem it solves
- workflow — planning, synthesis, deployment pipeline
- CNN implementation specifics — how NADA maps convolution layers to FPGA hardware, the parallelism model (directly connects to P_in, P_out, P_spatial)
- power estimation in NADA — what NADA currently does or does not do for power modeling, critical gap this thesis addresses
- limitations — maximum throughput constraints, power estimation accuracy, scope of supported layers
- relation to this thesis — framework as measurement extension of NADA, what is inherited and what is added

== Power Measurement Methodologies
// ~2 pages
- common measurement techniques — external power meters, board-level probes, on-chip power monitors (XADC/Intel power APIs)
- on-chip vs board-level tradeoffs — granularity vs practicality, what each captures, accuracy considerations
- analytical power models — roofline model and similar approaches, why analytical models are useful but insufficient for accurate empirical characterization
- existing energy characterization studies on FPGAs — prior work that measures rather than estimates power, metrics used and comparability
- evaluation metrics — power (W), energy (J), energy efficiency (GOPS/W), throughput-per-watt, why delta-power is appropriate metric for this study

== Research Gap
// ~1-2 pages
- lack of layer-level characterization — existing work benchmarks full networks or fixed architectures, not isolated layers across systematic parameter space
- comparability issues — different platforms, toolchains, measurement methods make cross-study comparison difficult, no standardized methodology
- parallelism asymmetry unexplored — prior work optimizes for throughput, energy implications of parallelism factor imbalance (P_in vs P_out) not systematically studied
- lack of automated measurement frameworks — existing characterization is manual and non-reproducible, no CI/CD integrated approach
- benchmarking philosophy — peak throughput focus vs energy efficiency focus, most studies report maximum performance rather than characterizing behavior across operating space
- contribution — automated, reproducible, layer-level energy characterization across real-world motivated parameter space on two FPGA platforms
