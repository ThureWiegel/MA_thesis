#import "@preview/charged-ieee:0.1.4": ieee

// for double-blind review process
#let notforreview(content) = [_\[hidden for double-blind review\]_]
#let blindcite(..keys) = [_\[hidden\]_]

#show: ieee.with(
  title: [A Framework for Automated Energy Measurements of Convolution Layers implemented on FPGAs],
  abstract: [
    Convolutional Neural Networks dominate modern vision workloads, and FPGAs offer an attractive deployment platform due to their reconfigurable architectures and energy efficiency. However, the energy behaviour of individual convolution layers under varying architectural configurations remains poorly understood. This paper presents an automated framework for systematic layer-level energy characterisation on FPGA hardware. A total of 1,440 convolution-layer configurations, derived from representative Deep Neural Network (DNN) layer geometries, were evaluated across Altera Arria 10 and Agilex 7 devices, together with frequency-scaling and operating-mode experiments. Differential energy per frame ($Delta E_"frame"$) was used to isolate computational energy costs. Measurements are highly repeatable, with run-to-run variation in $Delta E_"frame"$ below 0.4%.
    Results show that most parallelism and frequency configurations are approximately energy-neutral per frame: increases in power are largely offset by proportional throughput gains. Our measurements show that: Under extreme channel-parallelism imbalance, output-parallelism-dominant configurations incur a 5-6% energy penalty, whereas multipumping the DSPs increases $Delta E_"frame"$ by 25.4% while halving DSP utilisation. These results provide an empirical basis for energy-aware FPGA convolution-layer design and demonstrate a scalable methodology for future energy characterisation studies.
  ],
  // authors: (
  //   (
  //     name: "Anonymous Author",
  //     organization: [Blinded for Review],
  //     location: [Blinded for Review],
  //     email: "blinded@review.com"
  //   ),
  //   (
  //     name: "Anonymous Author",
  //     organization: [Blinded for Review],
  //     location: [Blinded for Review],
  //     email: "blinded@review.com"
  //   ),
  //   (
  //     name: "Anonymous Author",
  //     organization: [Blinded for Review],
  //     location: [Blinded for Review],
  //     email: "blinded@review.com"
  //   ),
  // ),
  index-terms: ("CNN", "FPGA", "Convolution Acceleration", "Energy Aware Planning"),
  bibliography: bibliography("references.bib"),
  figure-supplement: [Fig.],
)

= Introduction
Convolutional Neural Networks are the dominant computational model for vision-based inference and training tasks @Sze17. As deployment extends to edge and embedded systems, energy becomes a primary design constraint. FPGAs occupy a distinctive position in this landscape, offering reconfigurability alongside energy efficiency competitive with GPU implementations for floating-point workloads @NVSM17. A convolution layer's in-hardware energy consumption is not a fixed property of its geometry, but greatly varies with the operating clock frequency, which operating modes are active and especially with its level of hardware parallelization @AN04.
Data movement is the primary energy cost driver in today's CNNs, dominating arithmetic operations by several magnitudes @Hor14, and how the hardware is configured can produce measurable power differences between configurations with identical theoretical throughput @CKES17. Analytical power models cannot reliably account for these effects @AN04, hence direct empirical layer-level measurements are the only reliable path to actionable energy characterization.

Prior FPGA CNN accelerator literature is technically mature, but systematic layer-level energy characterization under controlled conditions remains uncommon @VKB18 @APSB18. Recent frameworks @ZFL16 @GWS18 #blindcite("KKS24") offer hardware/software co-design for training deep neural networks on FPGA clusters. However, such approaches prioritise throughput subject to resource constraints without any energy objective, leaving potentially significant energy differences between equal-throughput configurations unaddressed. This paper makes two main contributions: (i) an automated measurement framework for layer-level energy characterisation of weight-stationary FPGA convolution layers on Altera Arria 10 GX 1150 and Agilex 7 IA-840F hardware; and (ii) a systematic characterisation of 1440 baseline parallelism configurations together with targeted frequency sweep and operating mode evaluations.

= Background and Related Work

In weight-stationary dataflows, weight tiles are held stationary in on-chip BRAM across multiple input activations, minimising weight-fetch energy per output @CKES17. Hardware parallelism can be exposed through three factors: $Pi_"in"$ and $Pi_"out"$ (input and output channels processed concurrently) and $Pi_"spatial"$ (adjacent input pixels processed in parallel), together determining convolutional DSP utilisation as $"DSP" prop Pi_"in" times Pi_"out" times Pi_"spatial"$. Two configurations sharing the same DSP count can differ substantially in memory access behaviour: for example a high-$Pi_"out"$, low-$Pi_"in"$ split deepens the output accumulation tree, while the mirror configuration widens the input feed bandwidth without the same overhead @AN04.

FPGA CNN acceleration is well studied in terms of throughput @ZLS15 @VKB18 @Umu17, with parallelism selection universally framed as throughput maximisation subject to resource feasibility. Energy efficiency is invariably reported as an aggregate GOPS/W figure at full-network scale @APSB18, providing no basis for layer-level configuration selection under an energy objective. Training-mode frameworks including F-CNN @ZFL16, FPDeep @GWS18, and #blindcite("KKS24") similarly report only aggregate network-level metrics, without layer-level energy decomposition or systematic parallelism variation. On-chip vendor power estimation cannot reliably predict routing power contributions @AN04. This paper aims to fill this specific gap via a measurement-driven, configuration-indexed energy characterisation of the $(Pi_"in", Pi_"out", Pi_"spatial")$ design space.

= Framework and Experimental Methodology

The proposed framework automates the complete pipeline from layer specification to processed energy measurement without manual intervention. @framefig-paper illustrates the end-to-end architecture. Layer configurations are specified in a JSON manifest defining convolution geometry (kernel size $k$, spatial dimensions $H$ and $W$, input channels $C_"in"$, output channels $C_"out"$), test parameters ($f_"clk"$, test duration), and operating mode flags. From these, random permutations with varying parallelism parameters are generated. A script generates hardware descriptions for every permutation; a batch process then synthesises them in parallel. Once synthesis is complete, each resulting configuration is flashed to its target device and measured sequentially.

#figure(
  image("Graphics/FrameworkOverview.drawio.pdf", width: 95%),
  placement: top,
  scope: "parent",
  caption: [Measurement framework architecture. The CI/CD pipeline automates manifest ingestion, parallel synthesis, and sequential per-device measurement. The measurement client decouples experiment control from device hardware via a CCI.],
) <framefig-paper>


#figure(
  grid(
    columns: (1fr, 1fr),
    column-gutter: 1em,
    image("Graphics/Results/general/scatter_total.pdf"), image("Graphics/Results/general/scatter_increase.pdf"),
  ),
  caption: [(Left) Measured total active power versus Altera Power Analyzer total on-chip power estimate. (Right) Measured $Delta P$ versus Power Analyzer core dynamic power estimate. The identity line ($y = x$) is shown for reference.],
) <scatter-both>

The hardware under test is a weight-stationary convolution layer generated from parameterised SpinalHDL templates of the #notforreview[NADA] framework #blindcite("KKS24", "SS25"). A custom control top-level manages layer operation and measurement synchronisation through a Command and Control Interface (CCI). The CCI sequence is: the client issues a master seed, distributed to on-device RNGs to fill kernel parameters; the client then issues a start signal to begin generating input and gradient data streams; the hardware counts completed frames and sets a completion flag once the configured count is reached, precisely delimiting the active computation window. To remove host data-transfer overhead and eliminate non-DUT energy contributions, a Marsaglia XORshift LFSR @Mar03 generates all convolution parameters and data streams from seeds on-device.

The framework operates on a dedicated FPGA cluster of 3 Arria 10 GX 1150 (1,515 DSPs, 5.9 MB BRAM, $f_"test"$ = 150 MHz) and 2 Agilex 7 IA-840F boards (8,528 DSPs, 31.4 MB BRAM, $f_"test"$ = 250 MHz) in a temperature-controlled rack; $f_"test"$ includes headroom for a $2 times$ multipumping clock domain. Arria 10 draws power from its PCIe slot ($approx$61.1 Hz); Agilex 7 draws from three rails (PCIe slot, two 8pin PCIe plugs $approx$1.72 Hz each), interpolated to a common 5 Hz base and summed.

The comparison in @scatter-both highlights an important limitation of relying solely on vendor power-estimation tools. Total active power shows a clear positive correlation between simulation and measurement, indicating that the synthesis reports capture the dominant scaling trends of resource utilisation. However, the measured power increase exhibits noticeably greater dispersion relative to the simulated core dynamic power. This deviation is expected because the simulations do not fully model board-level effects. Consequently, simulated power is useful for coarse design-space exploration, but direct measurements remain necessary when comparing configurations whose energy differences are only a few percent.

The primary metric is differential energy per frame:
$
  Delta E_"frame" = (Delta P) / f_"frame", quad f_"frame" = f_"clk" / "CPF"
$
where $Delta P = P_"active" - P_"idle"$ isolates the layer's energy contribution from device standing power, and CPF is the analytically determined maximum of forward- and backward-pass cycles per frame. $Delta E_"frame"$ normalises for throughput, enabling direct comparison across configurations with different parallelism and clock frequency.

Each configuration follows a fixed phase sequence: warm-up (120 s first test on a device, 90 s subsequently), a 60 s idle baseline measurement, and an active computation phase until $f_"clk" / "CPF" times 240$ s of frames complete. Raw power traces are filtered with a second-order Butterworth low-pass filter (0.1 Hz cutoff for Arria 10, 0.04 Hz cutoff for Agilex 7) to suppress probe jitter. Configurations with $Delta P < 0.5$ W are excluded as they are below the noise floor.

Convolution geometries used in testing and validation were extracted from torchvision.models (v0.24.1) and keras.applications (v3.13) by exporting models at standard ImageNet resolution @Deng09 into ONNX @ONNX17. After excluding pointwise and spatially collapsed layers, 511 unique geometries remained. Distributional analysis shows $3 times 3$ kernels account for $approx$65% of configurations, $14 times 14$ is the most prevalent spatial resolution, and $approx$72% of layers are channel-symmetric, motivating a fixed $k = 3 times 3$, $H = W = 14$ anchor. Arria 10 baseline measurements were anchored at $C_"in" = C_"out" = 88$; Agilex 7 at $C_"in" = C_"out" = 200$. Each device family contributes 720 baseline permutations; on Arria 10, additional 240-permutation campaigns cover repeatability, 100 MHz and 200 MHz frequency sweeps, and DSP multipumping. These special operating modes are evaluated against the baseline anchor configuration to isolate their energy effects.

= Measurement Results

A repeatability validation re-synthesised and re-measured a baseline configuration on all three Arria 10 boards. Run-to-run variation in $Delta E_"frame"$ is below 0.4% (@fig-repeat), confirming that the synthesis-to-measurement pipeline introduces no systematic drift beyond inherent measurement noise.

$Delta E_"frame"$ decreases monotonically with higher DSP utilisation in a near-exponential trend, ranging from $approx$220 mJ/frame to $approx$6.4 mJ/frame for Arria 10 and from $approx$10.11 J/frame to $approx$4.9 mJ/frame for Agilex, respectively at the lowest and highest device resource utilization measured. This reflects the efficiency benefit of amortising fixed per-frame overhead across more parallel compute units, and defines the landscape within which the configuration-level effects below are assessed.

#figure(
  image("Graphics/Results/general/baseline_vs_repeat.pdf", width: 100%),
  caption: [Baseline versus repeatability run on Arria 10. $Delta E_"frame"$ variation is below 0.4% across all three boards, confirming measurement stability across full synthesis and deployment cycles.],
) <fig-repeat>

*Spatial parallelism.* For each fixed channel pair $(Pi_"in", Pi_"out")$, $Delta E_"frame"$ is constant across all measured $Pi_"spatial"$ values: spatial parallelism is energy-neutral per frame and is a free throughput lever on both devices. $Delta P$ scales linearly with increasing $Pi_"spatial"$ (mean $R^2 = 0.993$ across 46 valid pairs on Arria 10; 0.864 on Agilex 7), with throughput scaling proportionally, so the two effects cancel in $Delta E_"frame"$. Crucially, the per-pair slope of this increase varies quadratically with the product of channel parallelism $Pi_"in" dot Pi_"out"$ ($R^2 = 0.988$ on Arria 10; $R^2 = 0.900$ on Agilex 7 with substantially smaller curvature), spanning a factor of 26$times$ (0.033 to 0.852 W per step) across the measured domain. This three-way interaction between $Pi_"in"$, $Pi_"out"$, and $Pi_"spatial"$ means DSP count alone is insufficient to predict instantaneous power: the relative impact of $Pi_"spatial"$ scaling increases with higher resource utilization.

*Frequency scaling.* Comparing 100 MHz and 200 MHz on Arria 10, $Delta E_"frame"$ increases by only $+3.8%$, since doubling $f_"clk"$ doubles throughput and $Delta P$ by approximately the same factor. The 3.8% residual penalty is attributable to super-linear switching activity at tighter 200 MHz synthesis closure. Clock frequency is therefore a near-free throughput lever, not an energy efficiency lever. @fig-freq illustrates the near $2 times$ power scaling across the resource utilization range.

#figure(
  image("Graphics/Results/general/100v200sweep.pdf", width: 100%),
  caption: [Frequency sweep at 100 MHz and 200 MHz on Arria 10. $Delta E_"frame"$ increases by only 3.8% over the full range, confirming near energy-neutral frequency scaling.],
) <fig-freq>

*Channel parallelism asymmetry.* Channel asymmetry is quantified by the asymmetry factor:
$
  alpha = ((Pi_"out" - Pi_"in") / (Pi_"out" + Pi_"in"))
$
Across all valid Arria 10 baseline measurements, $Delta E_"frame"$ shows no systematic dependence on $|alpha|$: the throughput-normalised energy cost of a layer is determined by its total DSP count, not how that count is distributed between $Pi_"in"$ and $Pi_"out"$.
#figure(
  image("Graphics/Results/lr assym/left_right_heavy_diff.pdf", width: 100%),
  caption: [Mirror-pair $Delta E_"frame"$ percentage difference for $|alpha| > 0.5$ on Arria 10 and Agilex 7. Output-dominant excess reaches 5.88% (Arria) and 4.79% (Agilex) at $|alpha| > 0.8$, trending to zero below that threshold.],
) <fig-assym>

A directional effect emerges only at extreme splits. Mirror-pair analysis comparing configurations that share the same DSP count and $Pi_"spatial"$ but swap $Pi_"in"$ and $Pi_"out"$ reveals that $Pi_"out"$-dominant configurations incur higher $Delta E_"frame"$ at high asymmetry (@fig-assym). For $|alpha| > 0.8$, the mean $Delta E_"frame"$ excess is $+5.88%$ on Arria 10 and $+4.79%$ on Agilex 7, trending to zero below that threshold. The consistency across both device families confirms this is a hardware characteristic, not measurement noise, and is consistent with weight-stationary dataflow @CKES17: increasing $Pi_"out"$ deepens the output accumulation tree and raises output-side switching activity, while increasing $Pi_"in"$ widens input feed bandwidth without the same overhead.

*DSP multipumping* halves DSP utilisation while maintaining frame throughput by running the remaining blocks at $2 times f_"clk"$ #blindcite("KKS24"). Since frame throughput is preserved, any change in $Delta E_"frame"$ reflects a change in energy efficiency directly. In practice, $Delta E_"frame"$ increases by a mean of *+25.4%* across all DSP bins (@fig-multipumping), driven by super-linear energy scaling at double frequency. Multipumping is therefore a DSP resource reduction mechanism whose energy efficiency cost must be explicitly weighed against the capacity freed for other layers.

#figure(
  image("Graphics/Results/Special opmodes/baseline_vs_mp.pdf", width: 100%),
  caption: [Per-bin mean $Delta E_"frame"$ for inference-only baseline versus DSP multipumping on Arria 10. Baseline $f_"clk" = 150$ MHz, multipumped $f_"clk" = 300$ MHz. Multipumping increases $Delta E_"frame"$ by a mean of 25.4% in every DSP bin despite halving DSP utilisation.],
) <fig-multipumping>

*Application example.* To illustrate the system-level relevance of these layer-level costs, we apply the differential-energy characterisation as a planning objective in the #notforreview[NADA] training framework #blindcite("KKS24"): MobileNetV2 is built for a three-board Agilex 7 cluster once minimising only throughput (_baseline_) and once additionally ranking configurations by their measured differential energy (_energy-aware_), then measured over ten 60 s windows at batch size 256 (@tab-application). In both builds, multipumping is applied to the most DSP-intensive layers (about two thirds of all instantiated DSPs) to fit within the cluster's DSP budget; the resulting $+25.4%$ per-frame penalty is acceptable because, even at board level, idle power dominates ($P_"idle" approx 150$ W, $approx 75%$ of $P_"active"$), so throughput rather than per-frame compute energy sets the energy bill. The differential energy per frame is consequently near-identical for the two builds ($32.0$ vs $31.5$ mJ), while the energy-aware configuration choices realise $4.0%$ higher throughput and thereby lower energy per frame by $3.4%$, reaffirming that maximising utilisation is the dominant energy lever.

// Table 1: generated from the measurement data via
//   cd nada_data && uv run python gen_application_table.py
#include "nada_data/application_table.typ"

= Conclusion

This paper has presented an automated CI/CD framework for layer-level energy characterisation of weight-stationary FPGA convolution layers, applied to 1440 baseline configurations across Altera Arria 10 and Agilex 7. The framework produces reproducible $Delta E_"frame"$ measurements with sub-0.5% run-to-run variation. Validation against Altera Power Analyzer estimates confirms that simulated power captures dominant scaling trends but exhibits greater dispersion at the configuration level, underscoring the need for direct measurement when energy differences are small. The 36$times$ range in $Delta E_"frame"$ across DSP utilisation levels shows that maximising DSP utilisation is the dominant energy efficiency lever. Spatial parallelism and clock frequency are energy-neutral per frame and can be set freely for throughput. Channel asymmetry introduces a 5--6% $Delta E_"frame"$ penalty only at extreme splits ($|hat(alpha)| > 0.8$), attributable to accumulation-tree switching overhead in the weight-stationary dataflow. Multipumping imposes a 25.4% $Delta E_"frame"$ penalty in exchange for halved DSP utilisation. As an application example, ranking configurations by these layer-level costs in an energy-aware planner lowers a full MobileNetV2's per-frame energy by 3.4% through higher realised throughput, since idle power dominates and utilisation sets the energy bill at the system level.

The present study is scoped to a single representative anchor geometry ($3 times 3$, $14 times 14$) within one vendor ecosystem (Altera) and uses synthetic on-device data generation rather than real inference workloads. Within this scope, the results establish clear configuration-level energy trends and demonstrate that the automated framework can reliably detect effects as small as a few percent, providing a validated foundation upon which broader studies can build.

Future work should extend the framework along several axes: covering additional kernel sizes ($5 times 5$, $7 times 7$), and spatial resolutions to establish whether the observed energy-neutrality properties generalise beyond the current anchor point; incorporating real activation and weight distributions to assess the impact of data-dependent switching activity; evaluating non-Altera platforms (e.g., AMD/Xilinx) to determine vendor-independence of the findings; and developing predictive energy models calibrated against empirical measurements that can guide energy-aware layer-level design-space exploration without requiring exhaustive re-measurement.
