= Related Work

== CNN Accelerators
// ~1-2 pages
- acceleration landscape — motivate transition from general-purpose compute to accelerators
	- use @Sze17 for cross-platform architecture framing (CPU/GPU/ASIC/FPGA)
	- use @HLL22 as a complementary platform survey with more recent hardware (V100, A100, DianNao family)
	- use @Jou17 as canonical ASIC/NPU datacenter accelerator reference
	- use @Che14 for GPU DL software ecosystem (cuDNN as the library that made GPU training practical)
	- use @NVSM17 to anchor FPGA relevance against GPU baselines in DNN workloads
- platform comparison — establish role of each platform and position @fpga focus
	- GPU: training throughput baseline, ecosystem maturity (CUDA/cuDNN stack), high power -> @Mat20 @Che14
	- ASIC/NPU: peak efficiency, fixed function post-fabrication, datacenter deployment -> @Jou17 @KR06 @HLL22
	- FPGA: reconfigurable middle ground, competitive energy efficiency, fast iteration -> @NVSM17 @KR06
	- use @HLL22 for cross-platform energy/performance comparison table (GPU V100/A100, DianNao ASIC, FPGA)
	- benchmarking context and comparability caveat -> @Red20 @Mat20
- key tradeoffs — flexibility vs efficiency, development effort vs performance, energy-per-op vs throughput
	- use @KR06 for quantified area/speed/power gap between FPGA and ASIC
	- use @GZY19 @NVSM17 for energy-efficiency perspective vs throughput-centric reporting
	- use @HLL22 for supporting cross-platform efficiency numbers with modern hardware (V100, A100, DianNao)
- optimization strategies common across platforms
	- quantization/pruning context -> @LGW21 @APSB18
	- connect to thesis operating point: fp32 inherited from NADA, not directly comparable to INT8-focused leaderboards -> @KKS24 @KKS26

== FPGA Accelerators
// ~3-4 pages
- key milestones in FPGA CNN acceleration
	- roofline/resource-constrained design optimization -> @ZLS15
	- embedded FPGA full-network deployment -> @QWY16
	- throughput-optimized OpenCL flow -> @SCD16
	- HLS/compiler-style flows -> @Dur18 @VKB18
	- streaming/dataflow-specialized frameworks -> @Umu17 @Umu18
	- synthesis paper-level landscape summary -> @APSB18 @VKB18
	- emphasize common limitation: mostly inference-only focus -> @APSB18 @Umu17 @Dur18
- dataflow architectures and memory movement implications
	- taxonomy and theory (WS/OS/RS) -> @Sze17 @CKES16 @CKES17
	- energy/data-movement framing -> @CKES17
	- connect to FPGA mapping discussion and NADA weight-stationary variant -> @MCL17 @KKS24
- parallelism strategies in prior FPGA work
	- loop and dataflow optimization view -> @MCL17
	- throughput-centric factor selection and roofline constraints -> @ZLS15 @SCD16
	- key context statement: objective is throughput/GOPS, not energy minimization -> @ZLS15 @SCD16
- HLS vs explicit RTL generation
	- synthesizer-directed abstractions and productivity arguments -> @SCD16 @Dur18 @VKB18
	- contrast with explicit parameterized hardware generation in SpinalHDL/NADA -> @KKS24 @SS25
- limitations/challenges in prior work
	- inference-only dominance -> @APSB18 @Umu17 @Dur18
	- quantization-heavy reporting and limited fp32 comparability -> @APSB18 @GZY19
	- lack of standardized layer-level energy methodology -> @VKB18 @Red20

== NADA
// ~2-3 pages
- purpose and goal
	- introduce NADA as network-attached FPGA framework for CNN training/inference -> @KKS24 @KKS26
	- infrastructure context beneath NADA stack -> @Ste20 @SS25
- workflow and toolchain
	- planning, generation, synthesis, deployment flow -> @KKS24
	- cluster-scale extension and scheduling/resource handling -> @KKS26
- CNN implementation specifics relevant to this thesis
	- explicit parallelism parameters and mapping model -> @KKS24 @KKS26
	- fp32 operating point and implications for comparability/resource usage -> @KKS24
	- weight-stationary orientation and data-movement implications -> @KKS24
- energy modeling and planner objective
	- throughput-driven objective, no empirical energy term in planner -> @KKS24
	- argument for extending planner with empirical energy characterization -> bridge to this thesis contribution
- limitations and relation to this thesis
	- inherited constraints (layer support, mapping assumptions, fp32 datapath) -> @KKS24 @KKS26
	- added by this thesis: automated measurement workflow, CI/CD orchestration, large empirical sweep, energy-indexed configuration dataset

== Energy Characterization of FPGA Accelerators
// ~1.5-2 pages
// Note: basic power/energy theory (static vs dynamic, ΔP baseline subtraction) is covered in §2.5 and is not repeated here.
// This section surveys what prior work has actually measured, how, and why those results are not directly comparable to this study.
- empirical vs analytical characterization
	- analytical power-model basis and interconnect-dominance context -> @AN04 @SKH02 @Int12
	- motivation for board-level empirical measurement under realistic runtime behavior -> @AN04 @Int12
- what prior FPGA CNN studies usually report
	- full-network operating points and throughput-centric efficiency metrics (TOPS/W, GOPS/W, FPS/W) -> @NVSM17 @GZY19 @APSB18
	- limited treatment of layer-level isolation and factor-by-factor sweeps -> @GZY19 @VKB18
- training-energy context
	- configuration-sensitive training energy evidence (non-FPGA baseline context) -> @GZL24 @Mat20
	- gap statement for FPGA training-mode layer characterization remains -> connect to NADA/thesis scope
- comparability limitations
	- platform/toolchain/precision differences undermine direct cross-paper comparison -> @Red20 @Mat20 @GZY19
	- no standard layer-level FPGA energy benchmark protocol -> @VKB18 @APSB18

== Research Gap
// ~1 page
- lack of layer-level characterization
	- prior work centered on full networks or selected operating points -> @APSB18 @GZY19 @NVSM17
	- no systematic energy-first sweep over $(P_"in", P_"out", P_"spatial")$ across realistic layers
- parallelism asymmetry unexplored
	- throughput objective dominates factor selection in representative prior work -> @ZLS15 @SCD16 @MCL17
	- energy implications of different splits at fixed product remain unmeasured
- training-mode energy gap
	- FPGA literature is predominantly inference-only -> @APSB18 @Umu17 @Dur18
	- training adds backward/update traffic and compute, not isolated in prior FPGA layer-level studies -> @GZL24 context + NADA motivation
- reproducibility and automation gap
	- prior empirical studies are not CI/CD-style, large-scale, and layer-granular under a unified procedure -> @VKB18 @Red20
- thesis contribution statement (tie to sources)
	- empirical, automated, reproducible layer-level energy characterization in fp32
	- covers inference and training modes on two Intel FPGA platforms
	- produces energy-indexed configuration data potentially usable for NADA planner extension -> @KKS24 @KKS26
