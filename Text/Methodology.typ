
= Measurement Methodology <sec-methodology>

This chapter describes the experimental methodology used to characterize the energy behavior of @fpga\-based convolution layers. The goal is to obtain repeatable and comparable measurements across a broad range of convolution layer variations while balancing measurement execution time and hardware constraints. The methodology therefore combines systematic layer extraction from real-world models, constrained sampling of layer parameters, and automated deployment and measurement on two @fpga platforms.

The study follows an end-to-end flow: *model selection $->$ layer extraction $->$ parameter sampling $->$ hardware tests $->$ data processing*. Convolution layer configurations are first extracted from widely used model libraries to ensure measurement realism. Representative parameter ranges are then derived from these layers, and additional permutations are generated within device constraints to improve testing coverage. Each selected configuration is synthesized and evaluated on real @fpga hardware under controlled conditions using the automated framework described in the previous chapter. Finally, raw telemetry is collected, cleaned, and summarized into consistent and comparable metrics for analysis.

To ensure comparability and statistical validity, this chapter organizes measurements across multiple abstraction levels. A *layer configuration* refers to the basic convolutional geometry, including kernel size, channel counts, and spatial dimensions. A *layer permutation* describes the concrete hardware instance generated for a specific device, including parallelism factors, implementation constraints, and operating flags. Each configuration is evaluated through multiple *measurement runs*, where a single run corresponds to one execution of the measurement pipeline. This includes multiple *measurements* across multiple permutations on multiple @fpga *devices*. In this study, a *sample* represents the raw power-usage telemetry data that is returned as a time series by the @fpga measurement client and used in the analysis.

To support reproducibility, the study uses fixed tooling versions, standardized input dimensions, and consistent test phases (warm-up, baseline, and active measurement). Randomization of test order and validation runs are employed to assess and account for varying device operating conditions, systematic bias and measurement drift. The subsequent sections detail the data sources, parameter space definitions, sampling rationale, measurement procedure, and result processing steps.









== Parameter Space <paramspace>
This section defines the parameter space explored in the convolution layer measurements. Parameters are divided into two groups, *tunable parameters*, which can be defined by hand and are varied across measurement runs, and *constraint parameters*, which are derived from the test conditions set during permutation generation, as described in Chapter 5.

=== Tunable Parameters
All tunable parameters are specified in the @json manifest provided with each measurement run. They define the basic convolution layer configuration and operating conditions, and set bounds within which the framework generates feasible configuration permutations. Tunable parameters are split into *convolutional hyperparameters*, which define the layer geometry, and *hardware parameters*, which influence how the computations are mapped to @fpga.

==== Convolution Parameters
The convolution parameters describe the tensor and kernel geometry of a configuration. Kernel height/width ($k_h$, $k_w$) define the size of the convolution's sliding window. The input and output spatial dimensions ($H_"in"$, $W_"in"$) and ($H_"out"$, $W_"out"$) define the size of the layer's input and output feature maps. The input and output channel counts ($C_"in"$, $C_"out"$) determine the number of feature maps processed by the layer.

==== Hardware Parameters <hardwareparams>
In addition to the convolution geometry, the framework allows specifying device-level operating parameters. This includes the main operating frequency $f_"clk"$, which can be used to adapt measurements to different target devices and to evaluate sensitivity to varying operating conditions. The layer can be set to run in *inference-only* mode, which disables the backward pass and gradient updates. This can reduce memory usage and reflects the common deployment usage of such accelerators. @dsp *multipumping* can be enabled, assigning @dsp blocks to a dedicated clock domain running at $2 times f_"clk"$ to increase effective computation throughput. Finally, the *center masking* operating mode omits the multiply-accumulate operation for the center pixel of each kernel, reducing @dsp and memory utilization for the convolution.

=== Constrained Parameters
Constrained parameters are derived from the tunable parameters during project generation and are limited by device resources. The layer's output spatial dimensions are derived from the input height and width ($H_"in"$, $W_"in"$) and the selected kernel ($k$), padding ($Iota$), and stride ($S$). Since all configurations in this study use square kernels ($k_h = k_w$) and symmetric padding ($Iota_H = Iota_W$), the output dimension formula from @sec-conv-dims simplifies to the same expression for both axes:
$
H_"out" = floor((H_"in" - k_h + 2Iota_H) / S) + 1, quad W_"out" = floor((W_"in" - k_w + 2Iota_W) / S) + 1
$

The most relevant constrained parameters for performance are the framework-specific parallelism factors of the convolution implementation, denoted here as $Pi_"in"$, $Pi_"out"$, and $Pi_"spatial"$. The channel parallelism value denotes how many input and output channels are processed concurrently, while spatial parallelism denotes how many neighboring pixels on a single line are computed in parallel. While these values can be fixed for targeted tests, during large-scale measurements they are generated automatically by enumerating all feasible parallelism choices under the platform's resource constraints. Parallelism is treated as a main observed property of each generated configuration and later analyzed as a driver of performance and energy efficiency.









== Data Sources and Model Extraction
To ensure measurements stay applicable and relevant to real-world workloads, the tested layer configurations are derived from popular existing DNN architectures. Models were extracted from two widely used AI toolkits: PyTorch and Keras. Specifically, Keras models are taken from the keras.applications #footnote[version 3.13, accessed Dec. 2025] package and PyTorch models from torchvision.models #footnote[version 0.24.1, accessed Dec. 2025]. Both sources provide standardized reference architectures with pretrained weights and flexible input handling. Sampling models from these libraries covers both older and efficiency-oriented architectures (e.g. AlexNet and MobileNet) and more recent high-performance families (e.g. ConvNeXt). A full model overview, grouped by toolkit, is provided in @appendixmodels.

Because a model's spatial input resolution directly affects the convolutional geometry of layers contained inside it, all models are instantiated to fit the standardized ImageNet input RGB image ($224 times 224$ pixels spatially, 3 input channels) during extraction.

Although PyTorch offers a built-in model summary feature, this output is not available for Keras and is not designed for machine parsing. It omits and inconsistently reports attributes required for hardware configuration (e.g. padding and layer input shape). Instead, architectures are exported into the @onnx interchange format. @onnx provides a unified graph representation of neural networks that is framework agnostic and allows for training, storing and inference of models across a wide range of supported frameworks. PyTorch models are exported to @onnx via the built-in @onnx\-export workflow (`torch.onnx.export`), while Keras exports are converted using the tf2onnx package#footnote[version 1.16.1, accessed Dec. 2025]. The resulting @onnx graphs are parsed to identify convolution nodes and extract the layer parameters required for later statistical analysis and sampling, including kernel size, stride, padding, and input/output spatial dimensions.

Channel counts are inferred from the shape of the convolution weight tensor stored in the @onnx initializers, and parameter weights are dropped as they are not used further in this study. Prior to analysis, the resulting layer specifications are filtered to remove pointwise convolutions ($1 times 1$ kernels) and spatially collapsed layers ($1 times 1$ feature maps), as these represent special cases.










== Layer Importance Analysis and Sample Rationale
This section identifies the convolutional layers that are most relevant for hardware-based measurements and motivates the final selection of representative layer configurations for measuring. The analysis is based on the @onnx\-extracted layer set described in the previous section and employs two hardware-oriented proxy metrics: approximate *compute cost* and approximate *memory cost*. These proxies are chosen to reflect the dominant constraints encountered on the target devices while remaining independent of framework-specific execution details. 

=== Layer Set Preprocessing

Building on the filtered layer set defined in the previous section (i.e., after removing invalid @onnx entries, pointwise $1 times 1$ convolutions, and spatially collapsed $1 times 1$ feature maps), preprocessing focuses on consolidation for unbiased analysis. Within each architecture family $a$, layers with identical convolution geometry are merged into one configuration key $l$, while their repetition is retained as a count.

For coherent notation in this section, the following counts are used:

- $n_"dup"(l, a)$: number of occurrences of layer geometry $l$ within architecture family $a$.
- $n_"models"(a)$: number of extracted submodels for architecture family $a$.

Here, a *submodel* denotes one extracted model instance belonging to architecture family $a$. A *duplicate layer* denotes repeated occurrences of the same convolution geometry within that architecture family. This prevents repeated blocks from over-dominating the sample while preserving architecture-level frequency information. After preprocessing, *511* unique layer configurations remain. Of these, 94 configurations are shared across multiple architectures. Combining layers present more than once leaves *417* total unique layer configurations.

=== Compute Cost Proxy

To gauge the global importance of convolution layer configurations for test parameter selection, a static compute cost proxy is defined. This approximates the number of spatially independent multiply-accumulate operations ($"MacOps"$) for a layer geometry $l$:

$
"MacOps"(l) = k_h(l) dot k_w(l) dot C_"in"(l) dot C_"out"(l)
$

where $k_h$ and $k_w$ denote kernel height and width, and $C_"in"$ and $C_"out"$ denote input and output channel counts. This captures the dominant arithmetic term of convolution independently of batch size and spatial resolution. It also decouples static compute complexity from operating mode (inference-only versus full training including backward pass and parameter updates).

To prevent configurations that repeat frequently within only a few models from dominating the ranking, a prevalence-normalized score is used:
$
"MacOps"_"norm"(l, a) = "MacOps"(l) dot n_"dup"(l, a) / n_"models"(a)
$

The resulting normalized score represents *global compute pressure* by combining intrinsic per-layer compute complexity with architecture-level prevalence across extracted submodels.

=== Memory Cost Proxy and Feasibility Filtering

In addition to compute cost, memory capacity represents a critical constraint for on-device computation. A conservative lower-bound proxy for memory consumption is therefore derived from the compute cost proxy under 32-bit floating point parameter storage assumptions:

$
"Mem"_l approx "MacOps"(l) dot 4
$

where the factor 4 corresponds to the number of bytes per fp32 parameter value. While this approximation neglects auxiliary memory overhead in the design as well as dynamic memory utilization fluctuations from different layer operating modes, it nevertheless provides a consistent and architecture-agnostic estimate suitable for feasibility screening.

Layers whose estimated memory requirements $"Mem"_l$ exceed the available device memory are excluded from further consideration and sample selection. To account for framework overheads, intermediate buffers, and potential replication, as well as to reduce compile time during configuration generation, an additional overhead factor is applied. @tab:memory-fitting shows the proportion of layers that fit into each device's @bram under two overhead factors: 0.8, representing the default factor suggesteted by @Intel21AN903 and used throughout the @nada framework, and 0.5, representing a more conservative factor that trades reduced resource utilization for increased test throughput.

The comparison reveals at most a $5.5%$ difference in layer coverage between the two factors, suggesting that the overhead constraint is not the primary limiting factor for most architectures. However, this analysis shows that a small subset of model families, primarily EfficientNet and ConvNeXt, cannot be adequately covered using the available device classes, with at most 61.5% (EfficientNet) and 72.0% (ConvNeXt) of their layers satisfying the memory constraints on the larger Agilex boards even under the more lenient 0.8 overhead factor. For this study, the 0.5 overhead factor was chosen as a soft upper limit in sample selection, with selected configurations satisfying $"Mem"_l <= "Mem"_"device" dot 0.5$.

#linebreak()
#figure(
  table(
    columns: 3,
    align: (left, center, center),
    table.header(
      [*Device*], [*0.5x overhead*], [*0.8x overhead*]
    ),
    [Arria 10 GX], [57.3%], [62.8%],
    [Agilex 7], [76.5%], [81.6%],
  ),
  caption: [Percentage of layers fitting device @bram by overhead factor.]
) <tab:memory-fitting>
\

While memory usage per test can be controlled as described above, total @dsp usage cannot. As configured, parallelism factors are maximized for each permutation while remaining within resource constraints. This also means that total @dsp usage for full and inference-only operating modes cannot be directly compared, as the latter allows higher parallelism factors and therefore higher @dsp usage in the forward path by not provisioning @dsp resources for the backward pass.

=== Distributional Analysis of Feasible Layers <distfeasible>

The remaining set of constraint layers is further analyzed to identify the most dominant real-world convolutional patterns. The analysis focuses on three primary hyperparameter groups:

- kernel size ($k_h times k_w$),
- input and output spatial resolution, and
- input and output channel configurations ($C_"in", C_"out"$).

The kernel size distribution for the extracted unique layers is shown in @kernelfig. It highlights that kernel geometries are heavily concentrated around $3 times 3$ kernels, which account for $approx 65%$ of all feasible layers. Larger kernel sizes are increasingly less common, and top out at $11 times 11$ for regular, non-Transformer-based convolutional layers.
Spatial resolutions as shown in @spatialfig clusters primarily around lower-dimensionality feature maps, with $14 times 14$ being the most prevalent, closely followed by $7 times 7$ and $28 times 28$. The analysis also shows common spatial reductions by factor 0.5 between input and output, indicating a stride of $S = 2$.
Channel configurations are predominantly symmetric, with $approx 72.2%$ of layers exhibiting equal input and output channel counts, while $approx 27.8%$ correspond to asymmetric expansions or reductions. @channelfig shows the 30 most common channel configuration pairs and their relative occurrence frequencies. This clearly shows the prevalent symmetry and weighting towards $C_"in"|C_"out" >= 250$ for most layers.



#grid(
  columns: (55%, 55%),
  rows: (auto),
  grid.cell(
    colspan: 1,
    [#figure(
  image("../Graphics/kernel_size_distribution.pdf", width: 90%),
  caption: [Distribution of extracted Kernel pairs],
    )<kernelfig>]
  ),
    grid.cell(
    colspan: 1,
    [#figure(
  image("../Graphics/in_out_height_bubble.pdf", width: 90%),
  caption: [Distribution and Frequency of Spatial dimension pairs],
    )<spatialfig>]
  ),
    grid.cell(
    colspan: 2,
    [#figure(
  image("../Graphics/in_out_channels_bubble.pdf", width: 47%),
  caption: [Distribution of extracted feature map pairs],
    )<channelfig>]
  ),
)










== Experimental Design and Sample Selection

This section describes the experimental design and the systematic approach used to select representative layer configurations for measurement. The design translates the statistical findings from the previous section into a practical test plan that balances coverage of the extracted real-world parameter space with the constraints imposed by available hardware resources, synthesis time, and measurement effort. 

=== Design Rationale and Sampling Strategy

The experimental design is guided by three objectives: (1) to capture behavior representative of commonly deployed convolution layers, (2) to explore parameter regimes that stress different hardware resources and configurations (DSP blocks and various operating modes), and (3) to enable comparison across the two target devices while accounting for their differing resource capacities.

Based on the distributional analysis of feasible layers derived from ImageNet-sized model inputs in @distfeasible, three key observations inform the sampling strategy:

1. *Geometric symmetry and prevalence of small kernels.* The majority of convolutional layers use symmetric kernel geometries ($k_h = k_w$) and symmetric spatial dimensions ($H_"in" = W_"in"$). Furthermore, $3 times 3$ kernels dominate the extracted layer set, accounting for approximately 65% of configurations. Small spatial resolutions ($14 times 14$, $7 times 7$, $28 times 28$) are also prevalent. This concentration reduces the parameter space that must be explored while still maintaining representativeness. Small kernels and spatial dimensions also reduce memory pressure, making them practical choices for large-scale measurements.

2. *Symmetric and moderately large channel counts.* Channel configurations tend to be symmetric ($C_"in" = C_"out"$) in approximately 72% of extracted layers, and the most common channel counts fall in the range of 200-300 input/output channels. Larger channel counts are desirable from a measurement perspective because they enable a wider range of parallelism factors and therefore better exploration of varying device hardware utilization. However, channel counts must remain within device memory constraints, particularly for the smaller Arria 10 device.

3. *Device-specific resource profiles.* The two target device platforms differ substantially in available resources: the Arria 10 GX board provides approximately 5.9 MB of usable on-chip memory, while the Agilex 7 board provides approximately 31 MB. This difference necessitates device-specific test configurations to maximize resource utilization and measurement coverage on each platform. However, the relative resource utilization between the different devices should remain similar to allow for better result comparison and highlight potential trends in power usage.

=== Test Configuration Design

To systematically explore the parameter space while respecting these constraints, the study employs three measurement scenarios on Arria 10: *baseline*, *frequency-sweep*, and *special operating mode* configurations. Agilex 7 is evaluated with baseline configurations to focus measurement resources on the smaller device's resource constraints. Together, these scenarios cover representative real-world layer geometries as well as regimes that push @dsp utilization and on-chip memory usage toward device limits. The baseline configurations act as "anchors" from which variations are derived for testing.

*Baseline configurations* are designed to represent the most common layer geometries observed in the distributional analysis. These configurations use moderate channel counts that fit comfortably within device memory constraints, allowing for rapid synthesis and enabling a large number of parallelism permutations. 

The baseline set forms the core of the measurement campaign and is used to establish general trends in energy behavior across a broad range of configurations. For Arria 10, the baseline uses $C_"in" = C_"out" = 88$, while for Agilex 7, the larger memory budget allows $C_"in" = C_"out" = 200$. 

Both configurations use $3 times 3$ kernel and $14 times 14$ spatial resolution to cover the most common real-world configurations. For each device class, the baseline test set comprises 960 configuration-level test runs and forms the primary dataset for the parallelization optimization study.

*Special operating mode configurations* explore alternative execution styles on a subset of baseline configurations on Arria devices. These auxiliary test runs are conducted with @dsp multipumping and center-masking behavior enabled respectively, using identical layer geometry ($3 times 3$ kernel, $14 times 14$ spatial resolution) and baseline channel counts to enable direct comparison. To isolate the effect of these operating modes on @dsp operations, they are tested in inference only mode which prevents the unaffected gradient update operations from confounding the results.

The execution style is modified to isolate the impact of each operating mode on power draw and energy efficiency at fixed parallelism and frequency. Because these modes change the effective workload and execution semantics, the resulting measurements are reported separately from the baseline results.

*Frequency-sweep configurations* are designed to represent the baseline behaviour at different operating frequencies. For this, the first test in the baseline configuration set is redone at a lower, and higher operating frequency compared to the baseline set, which shows the throughput scaling behaviour of the device for different operating conditions.
// to push @dsp and memory usage toward device limits by maximizing channel counts while staying within the selected memory constraints. These configurations enable higher parallelism factors and therefore higher hardware and memory resource utilization. This is particularly relevant for understanding the scaling behavior of energy consumption with computational load under near-saturated device resource usage. The max-channel configuration used is $C_"in" = C_"out" = 280$ for Arria 10 devices. Convolutional geometries retain the $3 times 3$ kernel and $14 times 14$ spatial dimensions used in baseline tests to isolate the effect of channel-based hardware usage and parallelism from spatial and kernel-size effects. To maximize @dsp utilization within the memory budget, these tests are performed using the inference-only operating mode described in @hardwareparams, which skips the layer's backward pass and parameter updates and therefore requires fewer memory resources.

@tab:anchor-configs summarizes the geometric anchor configurations for each device and test set, including the estimated memory requirements for weight storage using fp32 parameters.
\
\
#figure(
  table(
    columns: 8,
    align: (left, left, center, center, center, center, center, center),
    table.header(
      [*Device*], [*Test Set*], [$bold(k_h)$], [$bold(k_w)$], [$bold(H_"in")$], [$bold(W_"in")$], [$bold(C_"in")$], [$bold(C_"out")$],
    ),
    [*Arria 10 GX*], [Baseline], [3], [3], [14], [14], [88], [88],
    [], [Special op-mode], [3], [3], [14], [14], [80], [84],
    [], [Frequency sweep], [3], [3], [14], [14], [80], [84],
    [*Agilex 7*], [Baseline], [3], [3], [14], [14], [200], [200],
  ),
  caption: [Anchor configurations for baseline, operating-mode, and frequency-sweep test sets.]
) <tab:anchor-configs>
\

=== Parameter Variation and Coverage

To extend coverage beyond the anchor configurations and to capture finer-grained variation in parallelism factors and hardware utilization, test runs are generated by varying channel counts around the baseline anchor. Specifically, $C_"in"$ and $C_"out"$ are independently varied within an $approx 10%$ range of the respective anchor values. This approach generates configurations with slightly different arithmetic properties, which in turn produce different parallelism factor enumerations during automated configuration generation.  The variation range is densely sampled at regular intervals around each anchor point to produce a grid of $(C_"in", C_"out")$ pairs. A complete listing of all tested permutations is provided in @appendixtested. This strategy increases the diversity of measured configurations without requiring an exhaustive grid search across the full parameter space.

The variation strategy is applied primarily to the baseline test sets, as these form the bulk of the measurement campaign. Auxiliary tests, such as the frequency sweep, as well as special operating-mode configurations, are tested on just the first baseline test due to synthesis time constraints and the ability to project power-usage trend changes from relatively fewer samples when compared to the extensive baseline test results.

=== Configuration Generation and Parallelism Enumeration

For each specified layer geometry, the automated framework described in Chapter 4 enumerates all feasible parallelism factor combinations ($Pi_"in"$, $Pi_"out"$, $Pi_"spatial"$) that satisfy the device resource constraints outlined in @paramspace. Each distinct parallelism factor tuple defines a unique hardware configuration.
When selecting channel counts, special care is taken to avoid values that admit only a small number of non-trivial divisors, such as prime numbers, because these offer only trivial factorizations and therefore severely restrict the available parallelism factor combinations. Formally, let

$
    D(n) = { d in N : 1 <= d <= n "and" d | n }
$

denote the set of positive divisors of $n$, and let $tau(n) = |D(n)|$ denote the corresponding divisor count. Channel counts are then chosen such that

$
    tau(C_"in") >= tau_"min", quad tau(C_"out") >= tau_"min",
$

for some threshold $tau_"min" > 2$. This avoids channel counts that are prime or nearly prime and improves the likelihood of obtaining rich factorization patterns for $C_"in"$ and $C_"out"$, thereby enabling a broader and more informative exploration of feasible parallelism configurations.
 

=== Hardware Operating Parameters and Experimental Controls

To ensure comparability across measurements, all configurations tested in this study are performed using identical hardware operating parameters for each device. For Arria 10, the operating frequency is set to 150 MHz, while for Agilex 7, it is set to 250 MHz. These frequencies represent stable operating points that have been validated during framework development and are chosen to balance power consumption against sufficient overhead to support special operating modes such as @dsp multipumping and skip-center behavior. On Arria 10, the same frequency is used for baseline, special operating mode configurations. Frequency sweep tests are performed at 100 MHz and 200 MHz to enable scaling behavior at perfect 2x scaling points.
 On Agilex 7, only baseline configurations are executed at the fixed 250 MHz operating point.

To assess measurement repeatability and stability and detect potential systematic drift, a subset of baseline configurations is measured twice on each device. This is achieved by executing the same measuring pipeline twice, using the identical manifest to avoid any changes in operating modes. These measurements are exclusively used to determine the quality of the main measurements and are not used for final analysis.













== Measurement Procedure <sec-measurement-procedure>

All tests follow a unified measurement procedure. Baseline measurement runs include layer definitions for both device classes, frequency-sweep, special operating mode, and non-baseline validation runs are executed on Arria 10 only. Layer definitions are offset based on the test's anchor layer as described above, and layers within each run are synthesized and tested together via batched child-jobs to ensure similar testing conditions. Per run, Arria 10 devices execute 80 configurations each, while Agilex 7 devices execute 120 configurations each due to the smaller number of available Agilex devices. Each synthesis batch contained two layer configurations.

Three measurement runs were performed based on the baseline anchor layer, yielding 720 permutation measurements for the baseline layer on both Arria 10 and Agilex 7. Auxiliary tests executed on Arria 10 yielded 240 permutation measurements each.

The testing control flow is consistent across all measurements. The per-configuration phase sequence and timeslots are summarized in @fig-procedure. For each synthesized layer permutation, the assigned device is flashed by the control script. Once flashing succeeds, a pause is introduced to allow the device to warm up from cold and for idle temperatures to stabilize. To account for residual heat in the device heat sinks for subsequent measurements, the warm-up time is reduced from 120 seconds for the first test to 90 seconds for all later tests. After the allotted warm-up time completes, baseline measurements are taken for 60 seconds.

Power measurement is triggered after baseline measurements complete by sending each test's randomly generated seed and @rng strategy values via the @cci. A listening agent starts recording the test-finished flag of the device. Once it is received, measurements are stopped and results are recorded in CSV format. After a 5 second pause, the next permutation bitstream is flashed to the device and the control flow starts again. For this study, all tests were configured to calculate 240 seconds worth of frames on both devices. During exploration, this test duration was deemed necessary to allow device thermal conditions to settle.

#figure(
  image("../Graphics/test_phases_gantt.pdf", width: 100%),
  caption: [Per-permutation measurement procedure timeline with phase durations and control events. Green phases mark the baseline and active measurement windows. Note that for the first test, the warm-up time is increased to 120 seconds to allow more time for the device to reach a stable temperature.]
) <fig-procedure>
\








== Data Processing and Metrics <sec-metrics>

Raw measurement results are obtained from each test job in @json format via the @mqtt telemetry interface. Each measurement sample contains the following data fields:

1. The device identifier (mnemonics),
2. The device voltage $V$ in volts,
3. The device current $I$ in amperes,
4. The instantaneous power $P = V dot I$ in watts,
5. The cumulative energy $E$ in joules (running total),
6. A timestamp $T$ in UNIX format (seconds since January 1, 1970 UTC).
\
Of these, the device identifier, timestamp, instantaneous power $P$, and cumulative energy $E$ are relevant for subsequent analysis with other fields being discarded.

Once measurements are completed, the raw telemetry data and layer permutation metadata (parallelism factors, convolutional geometries) for all generated layer permutations within a single test run is downloaded via the GitLab pipeline @api. This process automatically skips jobs that failed during synthesis or measurement, ensuring that only successfully completed tests are included in the analysis.

#linebreak()
#figure(
  table(
    columns: (0.6fr, 0.75fr, 0.75fr),
    align: (left, center, center),
    table.header(
      [*Probe*], [$"mean" F_S$], [$sigma$]
    ),
    [Arria 10 GX *PCIe*], [61.09505], [2.03512],
    [Agilex 7 *PCIe*], [1.72025], [0.04111],
    [Agilex 7 *Ext1*], [1.72029], [0.04114],
    [Agilex 7 *Ext2*], [1.72020], [0.04109],
  ),
  caption: [Sampling rates $F_S$ and sampling rate standard deviation in Hz across all recorded probes and devices.]
) <tab:samplingRate>
\
The lower power Arria 10-class devices receive their entire energy budget via a respective 12V PCIe slot $P_"pcie"$, while Agilex 7 devices also draw power from two auxiliary PCIe power connectors $P_"ext1"$ and $P_"ext2"$ in addition to the PCIe slot. @tab:samplingRate shows the average sampling frequency $F_S$ for each returned power value by device. Raw measurements, as shown in @agilexprobes, indicate that $P_"ext2"$ is the dominant measurement stream for Agilex devices, with $P_"pcie"$ and $P_"ext1"$ staying constant at $P_"pcie" approx 6.5W$ and $P_"ext1" approx 12.6W$, respectively.

To obtain comparable power values for each device class, the three power streams of Agilex 7 devices are linearly interpolated to a common timestamp base of 5 Hz and summed to obtain true total power for the device. 

#figure(
  image("../Graphics/agilex_power_rails.pdf", width: 100%),
  caption: [Agilex power probe behavior during layer computation. PCIe power marked in blue, power connector EXT1 marked in orange, and power connector EXT2 marked in green. EXT2 is the dominant power source for Agilex computation, while PCIe and EXT1 power remain effectively constant during the measurement.
  ]
)<agilexprobes>
\
*Timestamp normalization.* To enable temporal comparison across measurements, all timestamps $T$ are offset such that each measurement begins at $T = 0$. Given that phase durations (baseline, active measurement) remain constant across tests, this normalization simplifies the identification and extraction of measurement windows for baseline and active phases.

*Noise characteristics and smoothing.* Raw power values exhibit significant noise and device-specific jitter. Average peak-to-peak deviations for both devices raw and unfiltered power data are shown in @tab-jitter.

To remove measurement outliers and excessive jitter while preserving fundamental power trends, Butterworth filtering is applied to the raw power trace $P(t)$. A second-order low-pass Butterworth filter was chosen for its balance between effective jitter and oscillation reduction while preserving the overall shape of the power trace. Due to their differing sampling rates, measurements from the two device classes are filtered independently using device-specific cutoff frequencies. For Arria 10 measurements, a 0.1 Hz cutoff frequency provides effective smoothing while preserving the overall power trend, while for Agilex 7 measurements, a lower cutoff frequency of 0.04 Hz is used to account for the lower sampling rate. This split reduces jitter to a minimum for both devices while preserving overall trends in the data. @rawsmootharria and @rawsmoothagilex show the effect smoothing has on the raw power trace for measurements on both devices, with baseline and active measurement phases highlighted in green.
\
\
#figure(
  image("../Graphics/raw_vs_smoothed_arria.png", width: 100%),
  caption: [Comparison between example raw and Butterworth filtered power for Arria 10 devices. Cutoff frequency chosen as 0.1 Hz.
  ],
)<rawsmootharria>
#figure(
  image("../Graphics/raw_vs_smoothed_agilex.png", width: 100%),
  caption: [Comparison between example raw and Butterworth filtered power for Agilex 7 devices. Cutoff frequency chosen as 0.04 Hz.
  ],
)<rawsmoothagilex>
\
Due to the lower $F_S$ for Agilex devices, overall measurement quality is significantly reduced and aggressive smoothing values have to be applied to get stable results.

Based on the smoothed power measurements, average power usage values are calculated separately for the idle and active phases. Baseline (idle) power usage is calculated by averaging the samples in the interval $[T_0, T_60]$. The average power usage for the active phase is calculated from the interval $[T_("max"-65), T_("max"-5)]$, where $T_"max"$ denotes the timestamp of the hardware completion signal. Offsetting the active testing window back by 5 seconds avoids measurement anomalies that occur when the layer finishes calculations.
The average baseline power is defined as
$
P_"idle" = 1/n_"idle" sum_(t = T_0) ^ (T_60) P_t
$
where: $n_"idle"$ denotes the number of samples collected for the baseline phase.
Analogously, the average active power is given by
$
P_"active" = 1/n_"active" sum_(t = T_"max" - 65) ^ (T_"max" - 5) P_t
$
where $n_"active"$ denotes the number of samples collected for the active phase.

Two complementary metrics are derived from the averaged power values and used throughout the analysis.

The *power delta* $Delta P$ for a given configuration is defined as the difference between the average active and baseline power:
$
Delta P = P_"active" - P_"idle"
$
$Delta P$ captures the instantaneous power draw attributable to the layer's computation, isolated from static board and device power. It is the relevant metric for configurations that must satisfy a power budget or thermal constraint, where peak power draw determines feasibility regardless of how much useful work is performed. Configurations with $Delta P < 0.5 "W"$ are excluded from analysis as their signal falls within the residual noise floor of the measurement system.

The *energy efficiency* $Delta E_"frame"$ is defined as the energy consumed per processed frame:
$
Delta E_"frame" = Delta P / "frames"
$
where $"frames"$ is the layer's frame rate in frames per second as defined in @sec-cci, $f_"clk"$ is the device clock frequency in MHz, and $"CPF"$ (cycles per frame) is the number of clock cycles required to process one frame, derived analytically from the layer geometry and configured parallelism factors during layer generation. $Delta E_"frame"$ captures energy efficiency normalised to the amount of useful work performed.


The collection process returns two datasets for analysis:
- *Smoothed time series data* for each permutation as a @json
- *Measurement summaries* for all measurements within a test run as a .CSV file that contains the main measurement parameter values for each test: averaged power values for the baseline and active phases and the total energy usage in joules for the active phase. In addition, to help layer analysis, the summary file also contains the identifier of the measured device, as well as the detailed layer configuration permutations including convolutional geometries, the tested parallelism factors and operating mode flags.












== Measurement Validity and Limitations
Several factors affect the internal and external validity of the measurements. The following points summarize the main issues and assumptions regarding the measurement data and procedure, with mitigation steps taken to ensure data integrity and reliability.

- *Thermal effects and drift.* During testing, device power draw increases significantly with temperature due to rising leakage current and conductor resistance in the @fpga @soc. Prolonged runs are therefore required to reach thermal equilibrium by heat soaking the device heat sink. Because on-die temperature telemetry is not consistently available across devices, temperature cannot be explicitly controlled or reported; instead, longer warm-up and measurement windows are used to reduce drift and reach a stable temperature regime. Run order is randomized to avoid coupling specific configurations with early/late thermal states.

- *Scope of geometries and operating modes.* The main study focuses on convolution geometries that use small kernels and relatively low spatial resolutions and are executed in full training mode. Auxiliary tests (frequency sweep, multipumping, center masking) are evaluated only on one baseline geometry and are reported separately. As a consequence, the quantitative parallelization results are most directly applicable to prevalent $3 times 3$, $14 times 14$ convolution layers under full-training execution, while the auxiliary experiments provide qualitative insight into how alternative, less common operating conditions affect energy behavior at fixed geometry.

- *Measurement noise and jitter.* Raw power telemetry is noisy and shows device-specific jitter. Global smoothing reduces variance but does not remove all fluctuations. @tab-jitter shows the quantized residual (post-smoothing) deviations per device for Arria and Agilex boards, with ($"p2p"$) denoting the maximum measured deviation for the measurement window. Hence, configurations with small power deltas ($Delta P < 0.5 "W"$) are excluded from analysis to avoid noise-dominated results. Relatively long measurement periods of 60s (Arria $approx$ 3600 samples, Agilex $approx$ 300 interpolated samples) are used to average out transient spikes in measured device power draw.
\
#figure(
  table(
    columns: 4,
    align: (left, center, center, center),
    table.header(
      [*Device*], [$sigma$], [Peak-to-Peak (p2p)], [Max Absolute Deviation]
    ),

    [*Arria 10*], [], [], [],
    [device arria1], [0.006844], [0.035202], [0.019544],
    [device arria2], [0.012737], [0.063008], [0.035408],
    [device arria3], [0.026483], [0.147329], [0.082695],

    [*Agilex 7*], [], [], [],
    [device agilex1], [0.104016], [0.339557], [0.200332],
    [device agilex2], [0.008945], [0.030164], [0.017620],
  ),
  caption: [Average post-smoothing deviation in W for all Arria 10 and Agilex 7 devices, during active measurements]
) <tab-jitter>
\

- *Device offsets and board-to-board variance.* Baseline (idle) power differs between devices by up to ~0.87 W for Arria and ~2.2 W for Agilex, and minor variance in cooling can shift power values. This is handled by subtracting per-run baseline power to report $Delta P$, but it limits comparability of absolute power across boards and configurations. Cross-device comparisons are therefore presented primarily in relative terms and trends rather than absolute efficiency changes.

- *Synchronization and phase separation.* The telemetry stream is continuous while the experiment is phase-based (warm-up, baseline, active). Errors in phase alignment can bias averages. To mitigate this, phase transitions are controlled via explicit start/stop signals, and baseline/active windows are computed from stabilized regions, by avoiding data too close to the idle/active transition phase and omitting last 5 active seconds to avoid layer wind down artifacts.

- *Resource-bounded representativeness.* Device size greatly limits the feasible parameter space. @dsp availability restricts parallelism choices, and on-chip memory limits large convolutional geometries. @tab:memory-fitting illustrates the share of layers representable on the tested device classes using various overhead factors. Architectures that rely heavily on large layers (e.g., EfficientNet) are therefore under-represented and conclusions potentially less applicable to them.

- *Normalization assumptions.* Layer importance and sampling are based on theoretical hardware utilization (static @mac/@bram estimates), not on measured dynamic utilization as this directly depends on implementation specifics. This introduces approximation errors and overheads but provides a consistent, model-agnostic basis for prioritizing configurations across frameworks and model architectures for testing.

- *Toolchain and platform dependence.* Synthesis results (hardware utilization) and energy profiles can be sensitive to compiler versions and hardware configuration changes. The tests were performed with a fixed compiler version (Intel Quartus 25.3), and the hardware setup was unchanged throughout the measurement period. While the framework and results are generally robust, future reproducibility may be affected by toolchain or platform changes.

\
Despite these limitations, repeated runs show consistent qualitative trends (e.g., scaling with @dsp parallelism), and per-configuration power deltas are stable within $approx 0.03W$, supporting the reliability of comparative analysis within the feasible configuration space.

