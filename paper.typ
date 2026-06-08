#import "@preview/charged-ieee:0.1.4": ieee

#show: ieee.with(
  title: [A Framework for Automated Energy Measurements of Convolution Layers implemented on FPGAs],
  abstract: [
Convolutional neural networks (CNNs) dominate modern vision workloads, and Field-Programmable Gate Arrays (FPGAs) offer an attractive deployment platform due to their reconfigurable architectures and energy efficiency. However, the energy behaviour of individual convolution layers under varying architectural configurations remains poorly understood. This paper presents an automated framework for systematic layer-level energy characterisation on FPGA hardware. A total of 1,440 convolution-layer configurations, derived from representative deep neural network (DNN) layer geometries, were evaluated across Intel Arria 10 and Agilex 7 devices, together with frequency-scaling and operating-mode experiments. Differential energy per frame ($Delta E_"frame"$) was used to isolate computational energy costs. Measurements are highly repeatable, with run-to-run variation in $Delta E_"frame"$ below 0.4%. Results show that most parallelism and frequency configurations are approximately energy-neutral per frame: increases in power are largely offset by proportional throughput gains. Under extreme channel-parallelism imbalance, output-parallelism-dominant configurations incur a 5--6% energy penalty. Center masking reduces $Delta E_"frame"$ by 10.9% without additional resource cost, whereas DSP multipumping increases $Delta E_"frame"$ by 25.4% while halving DSP utilisation. These results provide an empirical basis for energy-aware FPGA convolution-layer design.
  ],
  authors: (
    (
      name: "Anonymous Author",
      organization: [Blinded for Review],
      location: [Blinded for Review],
      email: "blinded@review.com"
    ),
    (
      name: "Anonymous Author",
      organization: [Blinded for Review],
      location: [Blinded for Review],
      email: "blinded@review.com"
    ),
    (
      name: "Anonymous Author",
      organization: [Blinded for Review],
      location: [Blinded for Review],
      email: "blinded@review.com"
    ),
  ),
  index-terms: ("CNN", "FPGA", "Convolution Acceleration", "Energy Aware Planning"),
  bibliography: bibliography("references.bib"),
  figure-supplement: [Fig.],
)

= Introduction
Convolutional Neural Networks are the dominant computational model for vision-based inference and training tasks @Sze17. As deployment extends to edge and embedded systems, energy becomes a primary design constraint. FPGAs ccupy a distinctive position in this landscape, offering reconfigurability alongside energy efficiency competitive with GPU implementations for floating-point workloads @NVSM17. A convolution layers in-hardware energy consumption is not a fixed property of its geometry, but greatly varies with the operating clock frequency, which oeprating modes are active and especially with its level of hardware parallelization @AN04. 
Data movememnt is the primary energy cost driver in todays CNNs, dominating arithmetric operations by several magnitudes @Hor14, and how the hardware is configured can produce measurable energy differences between configurations with identical theoretical throughput @CKES17. Analytical power models cannot reliably account for these effects @AN04, hence direct empirical measurement is the only reliable path to actionable energy characterization.
// Convolutional neural networks are the dominant computational model for vision-based inference and training tasks @Sze17. As deployment extends to edge and embedded systems, energy becomes a primary design constraint. FPGAs occupy a distinctive position in this landscape, offering reconfigurability alongside energy efficiency competitive with GPU implementations for floating-point workloads @NVSM17. The energy consumption of a convolution layer is not a fixed property of the operation; it depends on how parallelism is configured, at what clock frequency the design operates, and which hardware operating modes are active @AN04.
//  Data movement consistently dominates arithmetic as the primary energy cost @Hor14, and how parallelism parameters partition that movement can produce measurable energy differences between configurations with identical theoretical throughput @CKES17. Analytical power models cannot reliably account for these switching-activity effects @AN04; direct empirical measurement is therefore the only reliable path to actionable energy characterisation.


The FPGA CNN accelerator literature is technically mature, but systematic layer-level energy characterisation under controlled conditions remains uncommon @VKB18 @APSB18. NADA (Network-Attached Deep Learning Accelerator) is a hardware/software co-design framework for training deep neural networks on Ethernet-connected FPGA clusters @KKS24. Its CP-SAT planner maximises throughput subject to resource constraints without any energy objective, leaving potentially significant energy differences between equal-throughput configurations unaddressed. This paper makes three contributions: (i) an automated CI/CD measurement framework for layer-level energy characterisation of weight-stationary FPGA convolution layers on Intel Arria 10 GX 1150 and Agilex 7 IA-840F hardware; (ii) a systematic characterisation of 1440 baseline parallelism configurations together with targeted frequency sweep and operating mode evaluations; and (iii) an energy penalty model integrated into the NADA CP-SAT planner and validated at network level.
= Background and Related Work

In weight-stationary dataflow @CKES17, weight tiles are held stationary in on-chip BRAM across multiple input activations, minimising weight-fetch energy per output. Hardware parallelism is exposed through three factors: $Pi_"in"$ and $Pi_"out"$ (input and output channels processed concurrently) and $Pi_"spatial"$ (adjacent input pixels processed in parallel), together determining DSP utilisation as $"DSP"  Pi_"in" times Pi_"out" times Pi_"spatial"$. Two configurations sharing the same DSP count can differ substantially in memory access behaviour: a high-$Pi_"out"$, low-$Pi_"in"$ split deepens the output accumulation tree, while the mirror configuration widens the input feed bandwidth without the same overhead @AN04.

FPGA CNN acceleration is well studied in throughput terms @ZLS15 @VKB18 @Umu17, with parallelism selection universally framed as throughput maximisation subject to resource feasibility. Energy efficiency is invariably reported as an aggregate GOPS/W figure at full-network scale @APSB18, providing no basis for layer-level configuration selection under an energy objective. Training frameworks similarly report only aggregate metrics @KKS24. On-chip vendor power estimation cannot reliably predict routing power contributions @AN04. The specific gap this paper fills is measurement-driven, configuration-indexed energy characterisation of the $(Pi_"in", Pi_"out", Pi_"spatial")$ design space, which prior dataflow analysis establishes the theoretical basis for @CKES17 but does not empirically isolate.

= Framework and Experimental Methodology

The proposed framework automates the complete path from layer specification to processed energy measurement without manual intervention. @framefig-paper illustrates the end-to-end architecture. Layer configurations are specified in a JSON manifest defining convolution geometry ($k$, $H$, $W$, $C_"in"$, $C_"out"$), test parameters ($f_"clk"$, test duration), and operating mode flags. A parent CI/CD job generates hardware projects for each permutation; a batched child pipeline synthesises them in parallel, after which configurations are flashed and measured sequentially per device.

#figure(
  image("Graphics/FrameworkOverview.drawio.pdf", width: 95%),
  placement: top,
  scope: "parent",
  caption: [Measurement framework architecture. The CI/CD pipeline automates manifest ingestion, parallel synthesis, and sequential per-device measurement. The measurement client decouples experiment control from device hardware via the CCI.]
) <framefig-paper>

The hardware under test is a weight-stationary convolution layer generated from parameterised SpinalHDL templates of the NADA framework @KKS24 @SS25. A custom control top-level manages layer operation and measurement synchronisation through a Command and Control Interface (CCI). The CCI sequence is: the client issues a master seed, distributed to on-device RNGs to fill kernel parameters; the client then issues a start signal to begin generating input and gradient data streams; the hardware counts completed frames and sets a completion flag once the configured count is reached, precisely delimiting the active computation window. To remove host data-transfer overhead and eliminate non-DUT energy contributions, a Marsaglia XORshift LFSR @Mar03 on-device generates all convolution parameters and data streams from decorrelated seeds.

The framework operates on a dedicated FPGA cluster of 3 certified Arria 10 GX 1150 (1,515 DSPs, 5.9 MB BRAM, $f_"test"$ = 150 MHz) and 2 certified Agilex 7 IA-840F boards (8,528 DSPs, 31.4 MB BRAM, $f_"test"$ = 250 MHz) in a temperature-controlled rack; $f_"test"$ includes headroom for a $2 times$ multipumping clock domain. Certification required reproducible flashing and consistent $Delta E_"frame"$ across a representative run. Arria 10 draws power from its PCIe slot (~61.1 Hz); Agilex 7 draws from three rails (~1.72 Hz each), interpolated to a common 5 Hz base and summed.

The primary metric is differential energy per frame:
$
  Delta E_"frame" = Delta P / f_"frame", quad f_"frame" = f_"clk" / "CPF"
$
where $Delta P = P_"active" - P_"idle"$ isolates the layer's energy contribution from device standing power, and CPF is the analytically determined maximum of forward- and backward-pass cycles per frame; in the NADA framework the two passes execute sequentially @KKS24, so the maximum governs frame time. $Delta E_"frame"$ normalises for throughput, enabling direct comparison across configurations with different parallelism and clock frequency.

Each configuration follows a fixed phase sequence: a cold warm-up (120 s first test on a device, 90 s subsequently), a 60 s idle baseline measurement, and an active computation phase until $f_"clk" / "CPF" times 240$ s of frames complete. Raw power traces are filtered with a second-order Butterworth low-pass filter (0.1 Hz cutoff for Arria 10, 0.04 Hz cutoff for Agilex 7) to suppress probe jitter. Configurations with $Delta P < 0.5$ W are excluded as below the noise floor.

Convolution geometries are extracted from torchvision.models (v0.24.1) and keras.applications (v3.13) by exporting models at standard ImageNet resolution @Deng09 into ONNX @ONNX17. After excluding pointwise and spatially collapsed layers, 511 unique geometries remain. Distributional analysis shows $3 times 3$ kernels account for ~65% of configurations, $14 times 14$ is the most prevalent spatial resolution, and ~72% of layers are channel-symmetric---motivating a fixed $k = 3 times 3$, $H = W = 14$ anchor. Arria 10 baseline measurements use $C_"in" = C_"out" = 88$; Agilex 7 uses $C_"in" = C_"out" = 200$. Each device family contributes 720 baseline permutations; on Arria 10, additional 240-permutation campaigns cover repeatability, 100 MHz and 200 MHz frequency sweeps, center masking, and DSP multipumping.

= Measurement Results

Synthesis success rates were 98.89% on Arria 10 and 89.13% on Agilex 7; the lower Agilex rate reflects routing difficulty on the larger fabric. A repeatability validation re-synthesised and re-measured the first baseline configuration on all three Arria 10 boards. Run-to-run variation in $Delta E_"frame"$ is below 0.4% (@fig-repeat), confirming that the synthesis-to-measurement pipeline introduces no systematic drift beyond inherent measurement noise. A consistent synthesis overhead of approximately 53 DSP blocks above the theoretical estimate is observed on Arria 10, attributable to control logic and routing primitives; this offset is uniform and does not distort energy scaling trends.

$Delta E_"frame"$ decreases monotonically with higher DSP utilisation in a near-exponential trend across all valid Arria 10 configurations, ranging from ~0.22 J/frame at low utilisation to ~0.006 J/frame near the device ceiling---a 36$times$ range. This reflects the efficiency benefit of amortising fixed per-frame overhead across more parallel compute units, and defines the landscape within which the configuration-level effects below are assessed.

#figure(
  image("Graphics/Results/general/baselineVrepeat.pdf", width: 100%),
  caption: [Baseline versus repeatability run on Arria 10. $Delta E_"frame"$ variation is below 0.4% across all three boards, confirming measurement stability across full synthesis and deployment cycles.]
) <fig-repeat>

*Spatial parallelism.* For each fixed channel pair $(Pi_"in", Pi_"out")$, $Delta E_"frame"$ is constant across all measured $Pi_"spatial"$ values: spatial parallelism is energy-neutral per frame and is a free throughput lever on both devices. The underlying mechanism is that $Delta P$ scales linearly with $Pi_"spatial"$ (mean $R^2 = 0.993$ across 46 valid pairs on Arria 10; 0.864 on Agilex 7), and throughput scales proportionally, so the two effects cancel in $Delta E_"frame"$. Crucially, the per-pair slope varies quadratically with the channel-parallelism product $Pi_"in" dot Pi_"out"$. On Arria 10 ($R^2 = 0.988$):
$
  s(x) = 1.37 times 10^(-4) x^2 + 8.06 times 10^(-3) x - 1.98 times 10^(-2)
$
where $x = Pi_"in" dot Pi_"out"$ and $s$ is in W per unit $Pi_"spatial"$. Slopes span a factor of 26$times$ (0.033 to 0.852 W per step) across the measured domain; the same positive trend holds on Agilex 7 ($R^2 = 0.900$) with substantially smaller curvature. This three-way interaction between $Pi_"in"$, $Pi_"out"$, and $Pi_"spatial"$ means DSP count alone is insufficient to predict instantaneous power: a model built on total DSPs would fail to capture the 26$times$ slope variation at identical utilisation.

*Frequency scaling.* Comparing 100 MHz and 200 MHz on Arria 10 (@fig-freq), $Delta E_"frame"$ increases by only $+3.8%$---the near-neutrality follows directly from the definition, since doubling $f_"clk"$ doubles throughput and $Delta P$ by approximately the same factor. The 3.8% residual penalty is attributable to super-linear switching activity at tighter 200 MHz synthesis closure. Clock frequency is therefore a near-free throughput lever, not an energy efficiency lever.

#figure(
  image("Graphics/Results/general/100v200sweep.pdf", width: 100%),
  caption: [Frequency sweep at 100 MHz and 200 MHz on Arria 10. $Delta E_"frame"$ increases by only 3.8% over the full range, confirming near energy-neutral frequency scaling.]
) <fig-freq>

*Channel parallelism asymmetry.* Channel asymmetry is quantified by the weighted asymmetry factor:
$
  hat(alpha) = ((Pi_"out" - Pi_"in") / (Pi_"out" + Pi_"in")) dot (Pi_"in" dot Pi_"out"), quad hat(alpha) in [-1, 1]
$
where $Pi_"in" dot Pi_"out"$ scales relative imbalance by channel-parallelism DSP count, giving greater weight to asymmetries across large parallelism pairs. Across all 711 valid Arria 10 baseline measurements, $Delta E_"frame"$ shows no systematic dependence on $|hat(alpha)|$: the throughput-normalised energy cost of a layer is determined by its total DSP count, not how that count is distributed between $Pi_"in"$ and $Pi_"out"$.

A directional effect emerges only at extreme splits. Mirror-pair analysis---comparing configurations that share the same DSP count and $Pi_"spatial"$ but swap $Pi_"in"$ and $Pi_"out"$---reveals that $Pi_"out"$-dominant configurations incur higher $Delta E_"frame"$ at high asymmetry (@fig-assym). For $|hat(alpha)| > 0.8$, the mean $Delta E_"frame"$ excess is $+5.88%$ on Arria 10 and $+4.79%$ on Agilex 7, trending to zero below that threshold. The consistency across both device families confirms this is a hardware characteristic, not measurement noise, and is consistent with weight-stationary dataflow @CKES17: increasing $Pi_"out"$ deepens the output accumulation tree and raises output-side switching activity, while increasing $Pi_"in"$ widens input feed bandwidth without the same overhead.

#figure(
  image("Graphics/Results/lr assym/left_right_heavy_diff.pdf", width: 100%),
  caption: [Mirror-pair $Delta E_"frame"$ percentage difference for $|hat(alpha)| > 0.5$ on Arria 10 and Agilex 7. Output-dominant excess reaches 5.88% (Arria) and 4.79% (Agilex) at $|hat(alpha)| > 0.8$, trending to zero below that threshold.]
) <fig-assym>

*Center masking* omits the multiply-accumulate for the center pixel of each $3 times 3$ kernel, evaluated on Arria 10 in inference-only mode. The operation reduction shortens frame time and eliminates the associated weight and activation memory fetches per frame. As memory access dominates CNN energy cost by orders of magnitude over arithmetic @Hor14, the per-frame memory traffic reduction is the primary efficiency mechanism. The result is a mean $Delta E_"frame"$ reduction of *10.9%* across all DSP bins (@fig-centermasking)---a genuine efficiency gain at zero resource cost and negligible impact on instantaneous power ($+0.75%$).

#figure(
  image("Graphics/Results/Special opmodes/skipcenterINF.pdf", width: 100%),
  caption: [Per-bin mean $Delta E_"frame"$ for inference-only baseline versus center masking on Arria 10. Center masking reduces $Delta E_"frame"$ by a mean of 10.9% in every DSP bin.]
) <fig-centermasking>

*DSP multipumping* halves DSP utilisation while maintaining frame throughput by running the remaining blocks at $2 times f_"clk"$, as implemented in the NADA framework @KKS24, evaluated on the same Arria 10 anchor. Since frame throughput is preserved by design, any change in $Delta E_"frame"$ reflects a change in energy efficiency directly. In practice, $Delta E_"frame"$ increases by a mean of *+25.4%* across all DSP bins (@fig-multipumping), driven by super-linear energy scaling at double frequency. Multipumping is therefore a DSP resource reduction mechanism whose energy efficiency cost must be explicitly weighed against the capacity freed for other layers.

#figure(
  image("Graphics/Results/Special opmodes/multipumpingINF.pdf", width: 100%),
  caption: [Per-bin mean $Delta E_"frame"$ for inference-only baseline versus DSP multipumping on Arria 10. Multipumping increases $Delta E_"frame"$ by a mean of 25.4% in every DSP bin despite halving DSP utilisation.]
) <fig-multipumping>

= Conclusion

This paper has presented an automated CI/CD framework for layer-level energy characterisation of weight-stationary FPGA convolution layers, applied to 1440 baseline configurations across Intel Arria 10 and Agilex 7. The framework produces reproducible $Delta E_"frame"$ measurements with sub-0.5% run-to-run variation. The 36$times$ range in $Delta E_"frame"$ across DSP utilisation levels shows that maximising DSP utilisation is the dominant energy efficiency lever. Spatial parallelism and clock frequency are energy-neutral per frame and can be set freely for throughput. Channel asymmetry introduces a 5--6% $Delta E_"frame"$ penalty only at extreme splits ($|hat(alpha)| > 0.8$), attributable to accumulation-tree switching overhead in the weight-stationary dataflow. Center masking provides an unconditional 10.9% $Delta E_"frame"$ improvement through reduced per-frame memory traffic; multipumping imposes a 25.4% $Delta E_"frame"$ penalty in exchange for halved DSP utilisation. Current measurements are scoped to $3 times 3$, $14 times 14$ configurations; generalisation to other geometries and Agilex 7 operating modes remains future work. An energy penalty model derived from these findings is integrated into the NADA framework's CP-SAT planner @KKS24; network-level validation against a throughput-only baseline is ongoing.
