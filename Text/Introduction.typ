= Introduction <sec-introduction>

== Overview and Motivation

Convolutional neural networks are the dominant computational model for vision-based inference tasks, spanning image classification, object detection, and segmentation @Sze17. As these workloads move from data centers to edge and embedded systems, energy consumption becomes a major design constraint: thermal envelopes, power budgets, and cooling limitations place hard bounds on sustained power draw. @fpga:pl occupy a distinctive position in this landscape, offering reconfigurability across compilation runs alongside energy efficiency competitive with @gpu implementations for inference at floating-point precision @NVSM17 @KR06. Their support for custom spatial dataflow architectures tailored to the arithmetic structure of convolution makes them a compelling deployment target for resource-constrained @cnn inference.

Effective deployment on @fpga hardware, however, requires more than a functionally correct implementation. The energy consumption of a convolution layer is not a fixed property of the operation: it depends on how parallelism is configured on a hardware level, at what clock frequency the design operates, and which hardware operating modes are active. These choices determine the number and arrangement of active @dsp blocks, the pattern of on-chip memory accesses, and the switching activity of the interconnect fabric which are direct drivers of dynamic power consumption @AN04 @MCL17. Data movement consistently dominates arithmetic as the primary energy cost in @cnn execution @Hor14 @CKES17, and how parallelism parameters partition that movement can produce measurable energy differences between configurations with identical theoretical throughput @Sze17. Analytical throughput models capture resource utilisation well but do not account for these switching-activity effects, making empirical measurement the most reliable path to actionable characterization of energy behaviour across a design space.

This makes systematic empirical characterization a practical challenge. The configuration space defined by a convolution layer's parallelism parameters, clock frequency, and available operating mode variants is large. Individually synthesizing, deploying, and measuring each candidate configuration is time-intensive and prone to experimental inconsistency. An automated and reproducible measurement infrastructure is therefore a prerequisite for meaningful coverage of this space.

== Problem Statement and Research Questions

The @fpga @cnn accelerator literature is technically mature, but systematic layer-level energy characterization under controlled conditions remains uncommon. Reported results are typically tied to specific fixed architectures optimized for throughput, with energy as a secondary metric @VKB18 @APSB18. Cross-publication comparison is further complicated by inconsistent measurement boundaries, precision assumptions, and reporting conventions @Red20. How individual hardware parallelism parameters contribute to power draw and energy efficiency has not been systematically isolated in prior work.

This thesis addresses this gap through the design and evaluation of an automated measurement framework targeting weight-stationary convolution layer implementations built on the @nada framework @KKS24. The framework enables systematic variation and measurement of layer configurations on real @fpga hardware, producing a dataset that supports controlled analysis of how design choices translate to energy cost. The study is guided by the following research questions:

+ How does the active power draw and energy efficiency of a weight-stationary @fpga convolution layer scale with its parallelism parameters ($Pi_"in"$, $Pi_"out"$, $Pi_"spatial"$)?
+ What effect does asymmetry between input-channel and output-channel parallelism have on power consumption and energy efficiency?
+ How do specialised operating modes (specifically center masking and @dsp multipumping) affect the power draw and energy efficiency of baseline configurations?

== Engineering Goal

To answer these questions, this thesis develops an automated measurement framework built on the hardware components of the @nada framework @KKS24. The framework takes user-defined convolution layer specifications, generates feasible hardware permutations within device resource constraints, and automatically deploys and measures each configuration on certified @fpga devices. The primary measurement target is the differential active power $Delta P = P_"active" - P_"idle"$, which isolates the convolution layer's contribution to device power draw from static and baseline consumption. From this, the differential energy efficiency metric $Delta E_"frame" = Delta P \/ f_"frame"$ is derived, where $f_"frame" = f_"clk" \/ "CPF"$ is the layer's analytically determined frame rate, enabling throughput-normalised comparison across configurations with different parallelism and clock frequency settings.

The framework automates the full pipeline from layer specification to processed measurement results, enabling consistent and reproducible characterization across large configuration spaces without manual intervention. It supports two @fpga device families, Intel Arria 10 and Intel Agilex 7, and accommodates operating mode variants including inference-only execution, center masking, and @dsp multipumping. Tested configurations are derived from convolution layers extracted from widely used @dnn model libraries, ensuring that the measured parameter space reflects realistic deployment workloads.

== Contributions

This thesis makes the following contributions:

- *Automated measurement framework*: An end-to-end pipeline for synthesizing, deploying, and measuring weight-stationary @fpga convolution layer configurations, integrating hardware generation, @cicd control, and telemetry collection.

- *Empirical characterization dataset*: Measurements of representative configurations across Arria 10 and Agilex 7, together with evaluations of special operating modes on a subset of Arria 10 configurations, providing a structured dataset of power and energy consumption scaling behaviour across the explored parameter space.

- *Parallelism asymmetry analysis*: Quantification of the effect of $Pi_"in"$/$Pi_"out"$ imbalance on power draw and energy efficiency, including a weighted asymmetry metric $hat(alpha)$ capturing both the direction and magnitude of channel parallelism asymmetry. Asymmetry is shown to affect instantaneous $Delta P$ but not $Delta E_"frame"$ at practically relevant channel-pair sizes.

- *Spatial parallelism scaling*: Characterization of the linear relationship between $Pi_"spatial"$ and $Delta P$ (mean $R^2 = 0.993$ on Arria 10; 0.864 on Agilex 7), and demonstration that $Pi_"spatial"$ is energy-neutral per frame, making it a free throughput lever with no $Delta E_"frame"$ penalty.

- *Operating mode characterization*: Empirical quantification of center masking and @dsp multipumping relative to inference-only baseline configurations on Arria 10. Center masking is shown to provide a $Delta E_"frame"$ reduction through shorter frame time and reduced memory traffic while leaving $Delta P$ unchanged, representing a real energy efficiency improvement at no resource cost. Multipumping is shown to increase both $Delta P$ and $Delta E_"frame"$ despite halving @dsp utilisation, functioning as a resource reduction mechanism at a measurable power and energy efficiency penalty.