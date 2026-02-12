### Measurement Methodology

#### Overview and study design

This chapter describes the experimental methodology used to characterize the energy behavior of @fpga\-based convolution layers. The goal is to obtain repeatable and comparable measurements across a broad range of convolution layer configurations while balancing experiment time and hardware constraints. The methodology therefore combines systematic layer extraction from real-world models, constrained sampling of layer parameters, and automated deployment and measurement on two @fpga platforms.

The study follows an end-to-end flow: model *selection → layer extraction → parameter sampling → hardware tests → data processing*. Convolution layer configurations are first extracted from widely used model libraries to ensure realism. Representative parameter ranges are then derived from these layers, and additional configurations are generated within device constraints to improve coverage. Each selected configuration is synthesized and evaluated on hardware under controlled conditions using the automated framework described in the previous chapter. Finally, raw telemetry is collected, cleaned, and summarized into consistent metrics for analysis.

To ensure comparability and statistical validity, measurements are organized across multiple abstraction levels. A *layer* refers to the abstract convolution description, including kernel size, channel counts, and spatial dimensions. A *configuration* denotes the concrete hardware instance generated for a specific device, incorporating parallelism factors and implementation constraints. Each configuration is evaluated through multiple *test runs*, where a single run corresponds to one execution using test input data and produces a *sample* in the form of time-series telemetry data.

To support reproducibility, the study uses fixed tooling versions, standardized input dimensions, and consistent test phases (warm-up, baseline, and active measurement). Randomization of test order and repeated/validation runs are employed to reduce systematic bias and drift in device operating conditions. The subsequent sections detail the data sources, parameter space definitions, sampling rationale, measurement procedure, and measurement result processing steps.



#### Parameter space
This section defines the parameter space explored in the convolution layer measurements. Parameters are divided into two groups, tunable parameters which can be defined by hand and are varied during exploration, and constraint parameters, which are derived from the set test conditions during configuration generation described in Chapter 5.

##### Tunable params
All tunable parameters are specified in the @json manifest provided before each measurment run. They define the convolution layer instance and the operating conditions, as well as set bounds within which the framework generates feasible configuration permutations. Tunable parameters are split into convolution hyperparameters, which define the layer geometry, and hardware parameters, which influence how the computation are mapped to the @fpga:pl.

###### Convolution params
The convolution parameters describe the tensor and kernel geometry used for a measurement. Kernel height/width ($k_h$, $k_w$) define the size of the sliding window. The input spatial dimensions ($H_{in}$, $W_{in}$) define the size of the input feature map. The input and output channel counts ($C_{in}$, $C_{out}$) determine the number of feature maps processed by the layer.

Although $C_{in}$ and $C_{out}$ are tunable, they are practically limited by on-chip memory capacity. As a lower bound on required storage, the kernel weights for the present fp32 convolution implementation alone require

$$
	mem{Byte}_{conv} = C_{in} \cdot C_{out} \cdot k_h \cdot k_w \cdot 4
$$bytes of memory for a forward pass.  Additional memory is required for potential replication and framework overhead. The concrete channel ranges used in the experiments are selected to remain within device-specific SRAM budgets.

###### Hardware params
In addition to the convolution geometry, the framework allows specifying device-level operating parameters. This includes the main operating frequencey $f_{clk}$, which can be used adapt measurements to different target devices and to evaluate sensitivity to operating conditions. The layer can be set to run in inference-only mode, which disables the backward pass and gradient updates. This can reduce memory usage and reflects common deployment usage of accelerators. Finally, 2× DSP multipumping can be enabled, assigning DSP blocks to a dedicated clock domain running at  $2 \times f_{clk}$ to increase effective troughput.

##### Constrained params
Constrained parameters are derived from the tunable parameters during project generation and are limited by device resources. The layers output spatial dimensions are derived from the input size ($H/W$) and the selected kernel ($k$), padding ($P$), and stride ($S$) trough: 
$$H/W_{out} = (H/W_{in}-k_{H/W}+2P_{H/W}) / S$$

The most relevant constrained parameters for performance are the framework-specific parallelism factors of the convolution implementation, denoted here as $P_{in}$, $P_{out}$, and $P_{spatial}$. Channel parallelism determines how many input and/or output channels are processed concurrently, while spatial parallelism determines how many independent spatial positions are computed in parallel. While these values can be fixed for targeted tests, during large-scale measurements they are generated automatically by enumerating all feasible parallelism choices under the platform’s resource constraints.

In particular, configurations are filtered by a DSP fitment condition. Broadly, a configuration is only considered if

$$
DSP_{device} > P_{in} \cdot P_{out} \cdot P_{spatial},
$$

where $DSP_{device}$ is the available DSP budget on the target FPGA (see table XXX ) and the product term approximates the static DSP cost induced by the chosen parallelism factors (excluding fixed overhead and auxiliary logic).


Parallelism is treated as an observed property of each generated configuration and later analyzed as a driver of performance and energy efficiency. Only configurations that satisfy device feasibility constraints (DSP availability, on-chip memory capacity, and framework overhead) are emitted for synthesis and measurement.




#### Data sources / model extraction
To make the measurements more general and applicable to real-world workloads, the tested convolution layer configurations are derived from widely used DNN architectures. Two widely used AI toolkits are used as source for these models to get the best real world coverage: Torchvision/PyTorch and Keras. Specifically, Keras models are taken from the keras.applications package (v3.13, accessed Dec. 2025) and PyTorch models from torchvision.models (v0.24.1, accessed Dec. 2025). Both sources provide standardized reference architectures with pretrained weights and flexible input handling. Sampling models from these libraries covers both earlier and efficiency-oriented architectures (e.g. AlexNet and MobileNet) and more recent high-performance families (e.g. ConvNeXt).

Because a models spatial input resolution directly affects convolution geometry inside it, all models are instantiated to fit the standardized ImageNet input of an (224x224x3) RGB image. Although PyTorch offers a built-in model summary, this output is not available for Keras and is not designed for machine parsing and omits or inconsistently reports attributes required for hardware configuration (e.g. padding and layer input shape).

Instead, architectures are exported into the ONNX interchange format. As described in Chapter 3, it provides a unified graph representation across both frameworks. PyTorch exports are produced via the built-in ONNX export workflow (torch.export), while Keras exports are converted using the tf2onnx package (v1.16.1). The resulting ONNX graphs are parsed to identify Convolution nodes (Netron node image) and extract the layer parameters required for later statistical analysis and sampling, including kernel size, stride, padding, grouping, and input/output spatial dimensions.

Channel counts are inferred from the shape of the convolution weight tensor stored in the ONNX initializers and the weight values are dropped as they are not used for further testing. Prior to analysis, the resulting layer specifications are filtered to remove layers with missing data as well as those performing pointwise convolution (1x1 Kernel)





#### Layer importance analysis, sample rationale
This section identifies the convolutional layers that are most relevant for hardware-based measurement and motivates the final selection of representative sample configurations. The analysis is based on the ONNX-extracted layer set described in the previous section and employs two hardware-oriented proxy metrics: approximate *compute cost* and approximate *memory cost*. These proxies are chosen to reflect the dominant constraints encountered on the target devices while remaining independent of framework-specific execution details.

=== Layer Set Preprocessing

First, the raw list of extracted convolution layers is cleaned and consolidated. Layers with missing or incomplete attributes arising from failed @onnx conversion are removed. In addition, pointwise (H_W|H = 1) convolutions are excluded, as they are outside the scope of this study. While such layers play an important role in modern architectures, their computational characteristics differ fundamentally from spatial convolutions and are therefore not considered in the measuremnents.

To avoid bias introduced by architectures that instantiate identical convolutional layers multiple times, duplicate layers with identical convolution geometry within the same architecture are merged and the number of identical layers is recorded. This approach preserves information about how frequently a layer appears in practice, while preventing overrepresentation of repeated blocks within a single architecture trough normalization. After preprocessing, *511* unique layer configurations remain. Of these, 94 configurations are shared across multiple architectures and are omitted for later analysis, leaving *417* total unique layer configurations.

=== Compute Cost Proxy

To gauge the importance of individual convolution layer configurations, a static compute cost proxy is derived by approximating the number of the layers ($l$) static spatial dimensity independant multiply–accumulate operations (*MacOp*), defined as

$
"MacOp"_"l" = k_h \cdot k_w \cdot C_"in" times C_"out"
$

where $k_h$ and $k_w$ denote the kernel height and width, and $C_"in"$ and $C_"out"$ denote the number of input and output channels, respectively. This captures the dominant arithmetic cost of a convolution independently of batch size and spatial resolution. This approach also seperates the compute cost from the layers operating mode, i.e. wether it is deployed in inference-only or full training mode including backwards pass and gradient updates.

To prevent layers that appear many times within a small number of models from dominating the analysis, the raw $MacOp$ cost is normalized by the number of models (and corresponding layer instances) in which the configuration occurs. The resulting normalized score represents a *global compute pressure*, reflecting both the intrinsic cost of the layer and its prevalence across the extracted model set.

=== Memory Cost Proxy and Feasibility Filtering

In addition to compute cost, memory capacity represents a critical constraint for on-device execution. A conservative lower-bound proxy for memory consumption is therefore derived from the compute cost under fp32 storage assumptions:

$"Mem"_"l" approx "MacOp"_"l" times 4$

where the factor 4 corresponds to the number of bytes per fp32 value. While this approximation neglects memory overhead in the design as well as dynamic memory utilization fluctuations from different layer operating modes, it nevertheless provides a consistent and architecture-agnostic estimate suitable for feasibility screening.

Layers whose estimated memory requirements exceed the available device memory are excluded from further consideration. To account for framework overheads, intermediate buffers, and potential replication, as well as to reduce compile time during configuration generation, an additional overhead factor is applied. (Table overhead) shows the proportion of layers that fit into each device's SRAM under two overhead factors: 0.8, representing the default factor used throughout the NADA framework, and 0.5, representing a more conservative factor that trades reduced resource utilization for increased test throughput.

The comparison reveals at most a $5.5%$ difference in layer coverage between the two factors, suggesting that the overhead constraint is not the primary limiting factor for most architectures. However, a small subset of model families, primarily EfficientNet and ConvNeXt, cannot be adequately covered using the available devices, with at most 61.5% (EfficeintNet) and 72.0% (ConNeXt) of their layers satisfying the memory constraints on Agilex boards even under the more lenient 0.8 overhead factor.

(table overhead)
| Device | 0.5 overhead | 0.8 overhead |
| :--- | :---: | :---: |
| Arria 10 GX | 57.3% | 62.8% |
| Agilex 7 | 76.5% | 81.6% |


=== Distributional Analysis of Feasible Layers

The remaining feasible layer set is analyzed to identify dominant real-world convolution patterns. The analysis focuses on three primary hyperparameter groups:

- kernel size ($k_h times k_w$),
- input and output spatial resolution, and
- input and output channel configurations ($C_"in", C_"out"$).

(img 1 kernel distribution barchart)
(img 2 spatial distribution plot)
(img 3 channel count distribution plot)

The kernel size distribution for the extracted unique layers is shown in (img 1 kernel). It shows that they are heavily concentrated around 3×3 convolutions, which account for $ approx 65%$ of all feasible layers. Spatial resolutions as shown in (img 2 spatial) cluster primarily around lower-dimensionality feature maps, with 14×14 being the most prevalent, closely followed by 7×7 and 28×28. The analysis also shows that spatial reductions by factor 0.5 appear commonly in lower spatiality ranges. Channel configurations are predominantly symmetric, with approximately 72.2% of layers exhibiting equal input and output channel counts, while 28.8% correspond to asymmetric expansions or reductions. (img 3 channel) shows the 30 most common channel configuration pairs and their relative occurrence frequencies. This clearly shows the prevalent symmetry and weighting towards $C_"in"/C_"out" geq 250$ for most layers channels.



#### Experimental design and sample selection
Based on the preceding analysis, the final measurement parameters are selected to balance measurement representativeness with study effort. Since two devices are being measured, independant test samples have been selected to best match their respective devices resource characteristics. 
From the statistical analysis of popular layers in the previous section. three main considerations regarding sampole selection have been developed:
- Spatial and kernel symmetry: Most widely used kernel geometries are symmetric in height and width, same as spatial dimensions. This reduces the number of potential conv geometries available for testing, makes generalization easier.
- based on stat analysis, small kernel sizes (3x3) most common. Small Spatial dimensions most common. Both reduce layers memory pressure and are favoured to oiptimize layer compilation complexity and measurmenet times.
- Larger channel counts common, mostly centered around 200--300 channels. Channel size maximation withing hardweare resource bounds shoudl be favoured since more / more varied parallelization factors acheiveable.

Based on these assumptions, three sets of tests were developed per device. These consist of one main baseline test set that has middle num of channels as extracted from common  (fitting) layers. This balances memory pressure and layer coverage. For this configuration, the most measurments were taken. Baseline tests allow for faster exploration of large param space and also validation of results across devices. Second, a smaller max-channel test set was used to measure a layers behaviour with high parallelism factors and therefore dsp/hardware utilization close to max device resources. Third, smaller test set to gauge behaviour at near max memory pressure using larger kernel sizes with larger spatial dimensoins but medium channel counts.

To find discrete hyperparameter values to test, available (memory fitting) layer configurations per device ordered and most common (as measured by layer occurance count established earlier) analyized. From these, following anchor configurations developed:

Table anchor configurations per device:
- baseline,
- max channels,
- memory pressure

k_h	k_w	img_h	img_w	ch_in	ch_out		cost (bit)	cost (MB)	cost (MB, inf only)
			
baseline	3	3	14	14	88	88		2230272	0.84	0.25
								0	0.00	0.00
								0	0.00	0.00
max channels	3	3	14	14	336	336		32514048	12.19	3.61
								0	0.00	0.00
mem pressure	7	7	56	56	96	96		14450688	5.42	1.61
								0	0.00	0.00
								0	0.00	0.00
															
baseline	3	3	14	14	200	200		11520000	4.32	1.28
								0	0.00	0.00
								0	0.00	0.00
max channels	3	3	14	14	768	768		169869312	63.70	18.87
								0	0.00	0.00
mem pressure	7	7	28	28	192	192		57802752	21.68	6.42
								0	0.00	0.00
								0	0.00	0.00
Arria	raw = 5.9 MB
Agilex	raw = 31 MB									
					

To capture more varied hardware utilization and layer configuration combinations, multiple test runs were conducted based on the main baseline test set. For this, the channel counts were varied withing a +- 15% range with the goal of capturing more arithmetric diversoity in paralleleism factors. An example, channel variations for arriu: 80->84, 84->84, 88->92, 78->80, 82->84, 88->90 etc. 

All tests perfomred using same hardware params, as described in prev section, 150mhz Arria, 200Mhz Agilex. No op mode changes like inference only, multipumping. 



#### Measurement procedure
- layers described above configured in manifest, including offset. Three offset layers tested at once. 
- Manifest layers duplicated once for validation testing, each offset layer tested twice

Each configured layer tested for 80 permutations -> since batching, two synthesis jobs per job -> Total 480 samples per test, with 240 unique samples across 3 layer permutations

- Layer testing flow used for measurements
    - warmup after flashing:    first time = 90s
                                subsequent = 30s
    gets/keeps fpgas in acceptable range compensated for by longer test duration
    - Baseline testing              60s
    - Image computation testing     200s


#### Data processing, metrics, cleaning etc. (collection script)
- data returned by layer test job contains power values (W) and timestamps (UNIX)
- sampling rate at 60.1 Hz, consistent across devices (table)
- Raw data very noisy: show plot/stdev

- after tests complete, measurement data for all relevant jobs donwloaded as artifact via API
    - layer configurations/generics donloaded
- only successful jobs downloaded, failed/stopped artifacts skipped

- sample timestamps normalized to start at t=0

- measurement data smoothed using sliding window
    - for before data: 60 (1s) sample smoothing window -> less baseline data available, relatively stable
    - for after data: 120 (2s) sample smoothing window -> more data available, drifts
    - constrained adaptive window, smaller should data be missing
- smoothing as independant blocks for before/after data to avoid overalpping on discrete phases (avoids blurring of data at intersection)

-from smoothed data:    idle power = average of first 60s
                        test power = average of last 60s (ommiting last 5 s of data due to layer behaviour anomalies when completing calculations)

- final data returned as smoothed time series data
- measurment summary returned contains only metrics such as idle power/poeer increase -> joined with layer configuration information for easier analysis





#### Measurement validity and limitations
Several factors affect the internal and external validity of the measurements. The following poins summarize the main issues and assumptions regarding the measurmenet data and procedure, with mitigation stepts taken to ensure data integrity and reliability.

- *Thermal effects and drift.* During testing, the devices power draw increases significantly with temperature due to rising leakage current and conductor resistance in the @fpga @soc. Prolonged runs are therefore required to reach thermal equilibrium by heat soaking the devices heatsink. Because on‑die temperature telemetry is not consistently available across devices, temperature cannot be explicitly controlled or reported; instead, longer warm‑up and measurement windows are used to reduce drift and reach a stable tmperature regime. Run order is randomized to avoid coupling specific configurations with early/late thermal states.

- *Measurement noise and jitter.* Raw power telemetry is relatively noisy and shows device‑specific jitter (plot jitter/noise). Global smoothing reduces variance but does not remove all fluctuations. Table (jitter) shows the quantized residual deviations per device for Arria and Agilex boards, with (p2p) denoting the maximum measured deviation for the measurement window. Hence, configurations with small power deltas (delta P_config < 0.5 W) are excluded from analysis to avoid noise‑dominated results. Relatively long measurement periods of 60s ($approx$ 3600 samples) are used to average out transient spikes in measured device power draw.
table: Arria / Agilex : std:dev | peak to peak

- *Device offsets and board‑to‑board variance.* Baseline (idle) power differs between devices by up to ~1 W, and minor variance in cooling can shift power increase values. This is handled by subtracting per‑run baseline power to report $delta\_power$, but it limits comparability of absolute power across boards and configurations. Cross‑device comparisons are therefore presented primarily in relative terms and trends rather than absolute efficiency changes.

- *Synchronization and phase separation.* The telemetry stream is continuous while the experiment is phase‑based (warm‑up, baseline, active). Errors in phase alignment can bias averages. To mitigate this, phase transitions are controlled via explicit start/stop signals, and baseline/active windows are computed from stabilized regions, by avoiding data too close to the idle/active transition phase and omitting last 5 active seconds to avoid layer winddown artifacts.

- *Resource‑bounded representativeness.* Device size greatly limits the feasible parameter space. @dsp availability restricts parallelism choices, and on‑chip memory limits large convolutional geometries. Table (fitting) illustrates the share of layers prepresentable on the tested device classes using various overhead factors. Architectures that rely heavily on large layers (e.g., EfficientNet) are therefore under‑represented and conclusions potentially less applicable to them.


- *Normalization assumptions.* Layer importance and sampling are based on theoretical hardware utilization (static MAC/DSP estimates), not on measured dynamic utilization as this directly depends on implementation specifics. This introduces approximation error but provides a consistent, model‑agnostic basis for prioritizing configurations across frameworks and model architectures.

- *Toolchain and platform dependence.* Synthesis results (hardware utilization) and energy profiles can be sensitive to compiler versions and hardware configuration changes. The tests were performed with a fixed compiler version (Intel Quartus 25.3), and the hardware setup was unchanged throughout the measurement period. While the framework and results are generally robust, future reproducibility may be slightly affected by toolchain or platform changes.


Despite these limitations, repeated runs show consistent qualitative trends (e.g., scaling with DSP parallelism), and per‑configuration power deltas are stable within ~0.01 W (table repeatability), supporting the reliability of comparative analysis within the feasible configuration space.
