= Abstract

Convolutional neural networks are the dominant approach for vision workloads, and FPGAs are an attractive deployment target for their reconfigurable spatial dataflow and competitive energy efficiency. Existing work is almost exclusively throughput-focused at network level, leaving the energy behaviour of individual convolution layers under varied hardware configurations largely uncharacterised. We present an automated CI/CD measurement framework for systematic layer-level energy characterisation on Intel Arria 10 GX 1150 and Agilex 7 IA-840F hardware, requiring no manual intervention across the full synthesis, deployment, and measurement pipeline. Using this framework we characterise 1440 baseline parallelism configurations across both device families, derived from representative layer geometries in widely deployed deep neural network model libraries, together with targeted frequency sweep and operating mode evaluations on Arria 10. Spatial parallelism and clock frequency are shown to be energy-neutral per frame. Extreme output-channel-dominant asymmetry incurs a 5--6% differential energy overhead. Center masking reduces differential energy per frame by 10.9% at zero resource cost; DSP multipumping increases it by 25.4%. These findings are distilled into an energy penalty model integrated into the NADA CP-SAT planner and validated at network level.


= Introduction

Convolutional neural networks are the dominant computational model for vision-based inference tasks, spanning image classification, object detection, and segmentation @Sze17. As deployment extends to edge and embedded systems, energy consumption becomes a primary design constraint: thermal envelopes, power budgets, and cooling limitations impose hard bounds on sustained power draw. FPGAs occupy a distinctive position in this landscape, offering reconfigurability across compilation runs alongside energy efficiency competitive with GPU implementations for floating-point inference @NVSM17 @KR06. Their support for custom spatial dataflow architectures, tailored to the arithmetic structure of convolution, makes them a compelling deployment target for resource-constrained CNN inference.

The energy consumption of a convolution layer is not a fixed property of the operation. It depends on how parallelism is configured in hardware, at what clock frequency the design operates, and which hardware operating modes are active. These choices determine the arrangement of active DSP blocks, on-chip memory access patterns, and interconnect switching activity---all direct drivers of dynamic power consumption @AN04 @MCL17. Data movement consistently dominates arithmetic as the primary energy cost in CNN execution: a DRAM access costs two to three orders of magnitude more than a floating-point multiply in 45 nm CMOS @Hor14, and how parallelism parameters partition data movement can produce measurable energy differences between configurations with identical theoretical throughput @CKES17. Analytical power models cannot account for these switching-activity effects, whose activity factors are unknown until after place-and-route and whose routing power contributions resist reliable prediction from structural descriptions alone @AN04 @SKH02. Empirical measurement is therefore the only reliable path to actionable characterisation of energy behaviour across the parallelism design space.

The FPGA CNN accelerator literature is technically mature, but systematic layer-level energy characterisation under controlled conditions remains uncommon. Results are typically tied to fixed architectures optimised for throughput, with energy as a secondary metric @VKB18 @APSB18, and cross-study comparison is further complicated by inconsistent measurement boundaries, precision assumptions, and reporting conventions @Red20. How individual parallelism parameters contribute to power draw and energy efficiency has not been systematically isolated.

This paper makes three contributions. First, we present an automated CI/CD measurement framework for layer-level energy characterisation of weight-stationary FPGA convolution layers, integrating hardware generation, synthesis, deployment, and power measurement without manual intervention across Intel Arria 10 GX 1150 and Agilex 7 IA-840F devices. Second, we characterise 1440 baseline parallelism configurations derived from representative layer geometries in published deep neural network model libraries, together with targeted frequency sweep and operating mode evaluations on Arria 10. Third, we derive an energy penalty model from these measurements, integrate it into the NADA CP-SAT planner @KKS24, and validate energy-aware plans against a throughput-only baseline at network level.

= Background and Related Work

== Weight-Stationary Convolution on FPGAs

A convolution layer maps an input feature map of spatial extent $H times W$ with $C_"in"$ channels through $C_"out"$ kernels of size $k times k$ to an output feature map of $C_"out"$ channels. In weight-stationary dataflow @CKES17, weight tiles are held in on-chip BRAM while input activations are streamed through the compute units, minimising weight-fetch energy per output. This is the dataflow strategy inherited from the NADA framework on which this work builds.

Hardware parallelism is exposed through three factors: $Pi_"in"$ and $Pi_"out"$, the number of input and output channels processed concurrently, and $Pi_"spatial"$, the number of adjacent input pixels processed in parallel. Together, these determine DSP block utilisation:
$
  "DSP" = Pi_"in" times Pi_"out" times Pi_"spatial"
$
Two configurations sharing the same DSP count can differ substantially in memory access behaviour. A high-$Pi_"out"$, low-$Pi_"in"$ split replicates the weight-fetch path and deepens the output accumulation tree, while the mirror configuration widens the input feed bandwidth without the same accumulation overhead. These structural differences produce different switching activity and therefore potentially different power consumption, even at identical theoretical throughput @AN04 @Sze17.

NADA (Network-Attached Deep Learning Accelerator) is a hardware/software co-design framework for training deep neural networks on Ethernet-connected FPGA clusters using layer parallelism @KKS24. Each layer is mapped to a dedicated hardware instance generated from parameterised SpinalHDL templates @SS25. A CP-SAT planner determines layer placements and parallelism parameters by maximising throughput subject to DSP, memory, and network bandwidth constraints, without incorporating any energy objective. This throughput-only objective leaves potentially significant energy differences between equal-throughput configurations unaddressed, motivating the present work.

== Related Work

FPGA CNN acceleration is well studied in throughput terms. Early work formalised loop unrolling and tiling under resource constraints and demonstrated scaling near roofline limits using analytical throughput models @ZLS15. OpenCL-based @SCD16 and HLS-based @Dur18 @VKB18 design flows, together with streaming ultra-low-precision pipelines such as FINN @Umu17 @Umu18, have since broadened the design space. Across all approaches, parallelism factor selection is framed as throughput maximisation subject to resource feasibility, treating configurations at the same DSP count as interchangeable from an energy perspective. Energy is reported as an aggregate GOPS/W or TOPS/W figure at full-network scale @APSB18 @GZY19, which conflates contributions from multiple layer types and operating points and provides no basis for selecting individual layer configurations under an energy objective.

Training-mode FPGA frameworks exist but share this limitation. F-CNN demonstrates fp32 streaming-datapath training on reconfigurable hardware @ZFL16; FPDeep scales fixed-point training across multi-FPGA clusters @GWS18; NADA extends this to layer-parallel training on Ethernet-connected clusters @KKS24. All three report energy at aggregate network level only, without layer-level decomposition or systematic parallelism parameter variation.

On-chip power estimation using vendor tools relies on activity propagation over post-synthesis netlists. Accuracy degrades when switching profiles depart from default assumptions---which occurs readily as parallelism factors or memory access patterns vary---and routing power, which constitutes a significant fraction of total FPGA dynamic power, cannot be predicted reliably from structural descriptions alone @AN04 @Int12. Published power figures are also not directly comparable across studies without aligned instrumentation boundaries, precision regimes, and workload definitions @Red20.

The specific gap this paper fills is the absence of measurement-driven, configuration-indexed energy characterisation of the $(Pi_"in", Pi_"out", Pi_"spatial")$ design space for weight-stationary FPGA convolution layers. Prior dataflow analysis establishes the theoretical basis for energy differences at equal compute products @CKES16 @CKES17, but does not empirically isolate those effects at the individual layer level under controlled conditions on real hardware.

= Framework and Experimental Methodology

== Automated Measurement Pipeline

The framework automates the complete path from layer specification to processed measurement results without manual intervention. @framefig-paper illustrates the end-to-end architecture. Layer configurations are specified in a JSON manifest that defines the convolution geometry ($k$, $H$, $W$, $C_"in"$, $C_"out"$), hardware parameters ($Pi_"in"$, $Pi_"out"$, $Pi_"spatial"$, $f_"clk"$, test duration), and operating mode flags (*inference_only*, *use_multipumping*, *skipcenter*). A parent CI job generates hardware projects for each permutation; a child pipeline then synthesises, flashes, and measures configurations sequentially per device. Synthesis jobs are batched at 40 per pipeline stage to respect runner availability limits, with excess jobs processed sequentially within the same batch.

The hardware under test is a weight-stationary convolution layer generated from parameterised NADA SpinalHDL templates @KKS24 @SS25. A custom control top-level manages layer operation, memory arbitration, and measurement synchronisation through a Command and Control Interface (CCI). To remove host data-transfer overhead and eliminate non-DUT power contributions from the measured signal, a Marsaglia XORshift LFSR RNG @Mar03 running on-device generates all convolution parameters and input/gradient data streams independently. Three decorrelated seeds derived from a single master seed drive the parameter, forward-data, and backward-data generators; the shift triple $(5, 13, 6)$ is pre-verified by Marsaglia.

#figure(
  image("Graphics/FrameworkDiagram.drawio.pdf", width: 100%),
  caption: [Measurement framework architecture. The CI/CD pipeline automates manifest ingestion, parallel synthesis, and sequential per-device measurement without manual intervention. The measurement client decouples experiment control from device hardware via the CCI.]
) <framefig-paper>

== Infrastructure and Protocol

*Hardware.* The framework operates on a dedicated FPGA cluster in a temperature-controlled server rack. Of 8 available Arria 10 GX 1150 boards, 3 were certified for measurement; of 4 Agilex 7 IA-840F boards, 2 were certified. Certification required reproducible flashing over an indefinite number of tests and consistent $Delta P$ values across a reduced representative run. @tab-devices summarises key device parameters. All reported measurements are obtained exclusively from certified boards.

#figure(
  table(
    columns: 3,
    align: (left, center, center),
    table.header(
      [*Parameter*], [*Arria 10 GX 1150*], [*Agilex 7 IA-840F*]
    ),
    [Certified / total boards], [3 / 8], [2 / 4],
    [DSP blocks (usable)],       [1,515], [8,528],
    [M20K BRAM],                 [2,313 (5.9~MB)], [12,272 (31.4~MB)],
    [Test frequency $f_"test"$], [150~MHz], [250~MHz],
  ),
  caption: [Device specifications. $f_"test"$ includes headroom for a 2$times$ multipumping clock domain. DSP and BRAM counts include NADA framework safety margins.]
) <tab-devices>

*Telemetry.* Arria 10 draws power exclusively from its PCIe slot, sampled at approximately 61.1 Hz. Agilex 7 draws from three rails (PCIe slot and two auxiliary connectors), each sampled at approximately 1.72 Hz; the three streams are linearly interpolated to a common 5 Hz base and summed to obtain total device power.

*Differential metrics.* All results are reported as differential quantities to isolate the layer's contribution from device standing power. The differential active power $Delta P$ is defined as:
$
  Delta P = P_"active" - P_"idle"
$
where $P_"idle"$ and $P_"active"$ are mean power over the idle and active measurement windows. From this, the differential energy per frame is:
$
  Delta E_"frame" = Delta P / f_"frame", quad f_"frame" = f_"clk" / "CPF"
$
where CPF (cycles per frame) is the analytically determined maximum of the forward- and backward-pass cycles per frame for the configured layer. $Delta E_"frame"$ normalises energy to the useful work performed, enabling throughput-neutral comparison across configurations with different parallelism and clock frequency.

*Measurement phases.* Each configuration follows a fixed phase sequence: a cold warm-up (120 s for the first test on a device, 90 s subsequently), a 60 s idle baseline measurement, and an active computation phase lasting until a frame count of $f_"clk" / "CPF" times 240"s"$ is reached. Raw power traces are filtered with a second-order Butterworth low-pass filter (0.1 Hz cutoff for Arria 10, 0.04 Hz for Agilex 7). The idle window is $[T_0, T_60]$; the active window is $[T_"max"-65"s",\ T_"max"-5"s"]$, where the 5 s trailing offset avoids layer wind-down artefacts. Configurations with $Delta P < 0.5$ W are excluded as below the noise floor.

== Sampling Strategy

*Layer geometry extraction.* Convolution layer geometries are extracted from torchvision.models (v0.24.1) and keras.applications (v3.13) by exporting models instantiated at standard ImageNet resolution ($224 times 224$ pixels, 3 input channels) into ONNX and parsing the resulting graphs. Pointwise ($1 times 1$ kernel) and spatially collapsed ($1 times 1$ feature map) layers are excluded, leaving 511 unique layer geometries. Distributional analysis of the feasible set reveals that $3 times 3$ kernels account for approximately 65% of configurations, $14 times 14$ is the most prevalent spatial resolution, and approximately 72% of layers are channel-symmetric ($C_"in" = C_"out"$). These three observations motivate fixing $k = 3 times 3$ and $H = W = 14$ across all measurement runs, covering the most prevalent real-world configurations while minimising memory pressure.

*Anchor configurations.* For Arria 10 baseline measurements, channel counts are anchored at $C_"in" = C_"out" = 88$, which fits comfortably within the 5.9 MB BRAM budget while permitting rich divisor enumerations. For Agilex 7, the larger 31.4 MB BRAM budget allows $C_"in" = C_"out" = 200$. Operating-mode and frequency-sweep experiments use a separate anchor of $C_"in" = 80$, $C_"out" = 84$ on Arria 10 to enable direct cross-mode comparison. In all baseline runs, $C_"in"$ and $C_"out"$ are varied independently within approximately 10% of the anchor value to diversify the divisor structure: channel counts are chosen to satisfy $tau(C) > tau_"min"$ (where $tau$ denotes the divisor count), avoiding prime-restricted factorizations that would severely limit feasible parallelism combinations.

*Campaign volume.* Each device family contributes 720 baseline permutations (3 runs $times$ 240 permutations per run across certified boards). On Arria 10, additional campaigns of 240 permutations each cover a repeatability validation, a 100 MHz frequency sweep, a 200 MHz frequency sweep, center masking, and DSP multipumping. All Agilex 7 measurements are baseline inference-only runs.

*Asymmetry metric.* To quantify the direction and magnitude of channel parallelism imbalance, we define the weighted asymmetry factor:
$
  hat(alpha) = ((Pi_"out" - Pi_"in") / (Pi_"out" + Pi_"in")) dot (Pi_"in" dot Pi_"out"), quad hat(alpha) in [-1, 1]
$
The product $Pi_"in" dot Pi_"out"$ scales the relative imbalance by the channel-parallelism DSP count, giving greater weight to asymmetries across large parallelism pairs. The result is normalised to $[-1, 1]$ by the maximum observed absolute value. Negative $hat(alpha)$ denotes $Pi_"in"$-dominant (input-heavy) configurations; positive $hat(alpha)$ denotes $Pi_"out"$-dominant (output-heavy) ones; balanced configurations have $hat(alpha) = 0$.

= Measurement Results

Synthesis success rates were 98.89% on Arria 10 and 89.13% on Agilex 7; lower Agilex rates are attributable to routing difficulty on the larger fabric and do not indicate systematic measurement problems. @tab-power-summary gives device-level power statistics. Arria 10 boards exhibit mean idle power of 21.1--22.0 W and peak active power of 30.1--30.7 W; Agilex 7 boards exhibit mean idle power of 32.0--34.1 W and peak active power of 78.6--79.1 W, reflecting the larger fabric and its associated static power draw.

#figure(
  table(
    columns: 4,
    align: (left, center, center, center),
    table.header(
      [*Device*], [*Idle (W)*], [*Peak active (W)*], [*Peak $Delta P$ (W)*]
    ),
    [Arria 10 (3 boards)], [21.1 -- 22.0], [30.1 -- 30.7], [8.1 -- 9.5],
    [Agilex 7 (2 boards)], [32.0 -- 34.1], [78.6 -- 79.1], [37.2 -- 37.4],
  ),
  caption: [Device power characteristics across the baseline measurement campaign. Inter-board spread is handled by per-run $Delta P$ subtraction; cross-device comparisons are presented in relative terms.]
) <tab-power-summary>

A repeatability validation on Arria 10 re-synthesised and re-measured the first baseline configuration set on all three boards. The mean absolute $Delta P$ difference between baseline and repeat runs is 0.019 W, within the post-smoothing probe jitter range, and run-to-run variation in $Delta E_"frame"$ is below 0.4%. No equivalent validation was conducted on Agilex 7; cross-run consistency on that platform is inferred from the internal coherence of $Delta P$ trends across the three baseline runs.

== Parallelism and Frequency Scaling

*Spatial parallelism.* For each fixed channel pair $(Pi_"in", Pi_"out")$, $Delta P$ is regressed against $Pi_"spatial"$ using a linear model. Across 46 valid pairs on Arria 10 (pairs with at least three distinct $Pi_"spatial"$ values), the mean $R^2$ is 0.993; 37 of 46 pairs achieve $R^2 >= 0.99$. Reduced fit quality in the remaining pairs is concentrated at small $Pi_"in" dot Pi_"out"$ values, where low absolute $Delta P$ increases the measurement noise contribution. On Agilex 7 (28 valid pairs), the mean $R^2$ is 0.864, with fit quality again degrading at small channel products. @fig-spatial(a) shows a representative example for the pair $(Pi_"in" = 2,\ Pi_"out" = 6)$ on Arria 10, where $Delta P$ rises from 0.72 W at $Pi_"spatial" = 2$ to 1.90 W at $Pi_"spatial" = 14$, a 166.8% increase, with a near-perfect linear fit.

The per-pair slope---the power cost per unit of $Pi_"spatial"$---varies systematically with the channel-parallelism product $Pi_"in" dot Pi_"out"$ and is not captured by DSP count alone. On Arria 10, the relationship is well described by a quadratic fit (@fig-spatial(b)):
$
  s(x) = 1.37 times 10^(-4) x^2 + 8.06 times 10^(-3) x - 1.98 times 10^(-2) quad (R^2 = 0.988)
$
where $x = Pi_"in" dot Pi_"out"$ and $s$ is in W per unit $Pi_"spatial"$. Slopes range from 0.033 to 0.852 W per spatial step across the measured domain---a factor of 26$times$---confirming that the three parallelism axes interact: $Delta P$ for a given $Pi_"spatial"$ value can only be predicted if the channel pair is also known. On Agilex 7 ($R^2 = 0.900$), the same positive trend holds but with substantially smaller curvature (quadratic coefficient $6.28 times 10^(-6)$ versus $1.37 times 10^(-4)$ on Arria), likely reflecting a combination of the larger Agilex fabric architecture and the wider domain on that device ($Pi_"in" dot Pi_"out"$ up to 303 versus 56 on Arria).

Since throughput scales proportionally with $Pi_"spatial"$, and $Delta P$ scales at the same rate, the two effects cancel in $Delta E_"frame" = Delta P / f_"frame"$: spatial parallelism is energy-neutral per frame across the full measured range on both devices and is therefore a free throughput lever.

*Channel parallelism asymmetry.* @fig-assym(a) shows $Delta E_"frame"$ as a function of $|hat(alpha)|$, pooled across all 711 valid Arria 10 baseline measurements. Absolute $Delta E_"frame"$ shows no systematic dependence on $|hat(alpha)|$ across the full measured range: the throughput-normalised energy cost of a layer is determined primarily by its total DSP count rather than how that count is distributed across $Pi_"in"$ and $Pi_"out"$.

A directional effect emerges only at extreme splits. Mirror-pair analysis---comparing configurations that share the same DSP count and $Pi_"spatial"$ but have $Pi_"in"$ and $Pi_"out"$ swapped---reveals that $Pi_"out"$-dominant configurations systematically incur higher $Delta E_"frame"$ than their $Pi_"in"$-dominant counterparts at high asymmetry (@fig-assym(b)). For $|hat(alpha)| > 0.8$, the mean percentage excess is $+5.88%$ on Arria 10 and $+4.79%$ on Agilex 7; the effect trends to zero below $|hat(alpha)| = 0.8$. This directional bias is consistent with weight-stationary dataflow structure @CKES17: increasing $Pi_"out"$ deepens the output accumulation tree and raises output-side switching activity, while increasing $Pi_"in"$ widens the input feed bandwidth without the same accumulation overhead. The effect is small in absolute terms but consistent across both device families, confirming it is a hardware characteristic rather than measurement noise.

#figure(
  grid(
    columns: (1fr, 1fr),
    gutter: 6pt,
    image("Graphics/Results/lr assym/LR_joule_per_asssymmetry.pdf", width: 100%),
    image("Graphics/Results/lr assym/left_right_heavy_diff.pdf", width: 100%),
  ),
  caption: [(a) Mean $Delta E_"frame"$ versus binned $|hat(alpha)|$, pooled across all Arria 10 baseline measurements ($n = 711$). Absolute energy per frame shows no systematic dependence on asymmetry. (b) Mirror-pair percentage difference in $Delta E_"frame"$ for $|hat(alpha)| > 0.5$ on Arria 10 and Agilex 7. The output-dominant excess reaches a mean of 5.88% (Arria) and 4.79% (Agilex) at $|hat(alpha)| > 0.8$, trending to zero below that threshold.]
) <fig-assym>

#figure(
  grid(
    columns: (1fr, 1fr),
    gutter: 6pt,
    image("Graphics/Results/spatial/spatial_scaling_example.pdf", width: 100%),
    image("Graphics/Results/spatial/spatial_slope_vs_lr_dsp_count.pdf", width: 100%),
  ),
  caption: [(a) $Delta P$ versus $Pi_"spatial"$ for the pair $(Pi_"in" = 2,\ Pi_"out" = 6)$ on Arria 10, illustrating near-perfect linear scaling (166.8% increase from $Pi_"spatial" = 2$ to 14). (b) Per-pair $Delta P$ slope versus the channel-parallelism product $Pi_"in" dot Pi_"out"$ for all 46 valid pairs on Arria 10, with quadratic fit ($R^2 = 0.988$). The 26$times$ slope range across the domain confirms that DSP count alone does not predict power.]
) <fig-spatial>

*Frequency scaling.* Two additional runs on Arria 10 re-measured the first baseline configuration at 100 MHz and 200 MHz. Moving from 100 to 200 MHz raises $Delta P$ by $+107.6%$, super-linear relative to the frequency ratio, reflecting higher switching activity and routing overhead at the tighter 200 MHz synthesis closure. $Delta E_"frame"$ increases by only $+3.8%$, consistent with the definitional cancellation: doubling $f_"clk"$ halves $t_"frame" = "CPF"/f_"clk"$ while $Delta P$ roughly doubles, leaving $Delta E_"frame" = Delta P times t_"frame"$ approximately flat. Frequency, like spatial parallelism, is therefore a free throughput lever---it raises instantaneous power draw substantially but delivers a proportional throughput gain with negligible $Delta E_"frame"$ penalty.

== Operating Modes

Both alternative operating modes were evaluated on Arria 10 in inference-only mode, using the $C_"in" = 80$, $C_"out" = 84$ anchor configuration. Removing the backward pass isolates forward-pass energy and prevents the gradient update phase from confounding the comparison. All results are reported relative to an inference-only baseline at 150 MHz.

*Center masking* omits the multiply-accumulate operation for the center pixel of each $3 times 3$ kernel, reducing arithmetic workload by one ninth and eliminating the associated weight and activation memory fetches per frame. $Delta P$ remains essentially unchanged ($+0.75%$ relative to baseline), confirming no additional switching activity. The reduction is entirely in frame time: fewer cycles per frame means each frame completes faster at the same instantaneous power, and since memory access is the dominant energy cost in CNN execution @Hor14, the reduction in per-frame memory traffic is the primary mechanism. The result is a mean $Delta E_"frame"$ reduction of *10.9%* across all DSP bins---a genuine improvement in energy efficiency at no resource cost. Applicability depends on whether the center kernel element can be omitted without unacceptable accuracy loss for the target network.

*DSP multipumping* halves the DSP count relative to the inference baseline while maintaining equivalent frame throughput by running the remaining DSP blocks at $2 times f_"clk"$ @KKS24. Since frame throughput is preserved by design, any change in $Delta P$ translates directly into $Delta E_"frame"$. In practice, $Delta P$ increases by $+24.5%$: each multipumped DSP block consumes substantially more than twice the power of its baseline counterpart at $2 times f_"clk"$, consistent with super-linear dynamic power scaling. The result is a mean $Delta E_"frame"$ penalty of *+25.4%* across all DSP bins (@fig-opmodes). Multipumping is therefore a DSP resource reduction mechanism only; its energy cost must be explicitly weighed against the DSP capacity freed for other layers.

#figure(
  grid(
    columns: (1fr, 1fr),
    gutter: 6pt,
    image("Graphics/Results/Special opmodes/skipcenterINF.pdf", width: 100%),
    image("Graphics/Results/Special opmodes/multipumpingINF.pdf", width: 100%),
  ),
  caption: [Per-bin mean $Delta E_"frame"$ (J/frame) versus theoretical DSP count for inference-only baseline versus (a) center masking and (b) multipumping on Arria 10. Center masking reduces $Delta E_"frame"$ by a mean of 10.9% in every bin; multipumping increases it by a mean of 25.4%.]
) <fig-opmodes>

= Network-Level Validation

= Conclusion