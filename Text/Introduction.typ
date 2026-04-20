= Introduction <sec-introduction>

== Overview and Motivation

Field-programmable gate arrays have become an attractive platform for deploying deep neural network inference workloads, offering a balance of reconfigurability, parallelism, and energy efficiency that positions them between general-purpose processors and fixed-function accelerators. Among deep neural network architectures, convolutional neural networks remain dominant across image classification, object detection, and segmentation tasks, and their regular, data-parallel structure maps naturally to spatial dataflow implementations on @fpga hardware.

Effective deployment, however, requires more than a functionally correct implementation. Energy consumption is a first-order constraint in edge and embedded inference scenarios, where thermal envelopes and power budgets are tightly bounded. Understanding how design choices — parallelism configuration, operating frequency, and specialised operating modes — translate into measurable power draw is therefore essential for efficient design space exploration. Yet this understanding cannot be derived analytically in a straightforward way: the interaction between architectural parameters, device resources, and actual dynamic power is complex and device-specific, making empirical characterization the most reliable path to actionable insight.

Systematic empirical characterization, however, presents a practical challenge. The configuration space defined by a convolution layer's geometry, its hardware parallelism parameters, and available operating mode variants is large. Individually synthesizing, deploying, and measuring each candidate configuration is time-intensive and prone to experimental inconsistencies. An automated and reproducible measurement infrastructure is therefore a prerequisite for meaningful coverage of this space.

== Problem Statement and Research Questions

Despite the recognized importance of energy characterization in @fpga-based @cnn accelerator development, no established methodology exists for automated, systematic power measurement across a broad range of convolution layer configurations on real @fpga hardware. Existing work typically reports energy figures for fixed architectures without exploring how individual hardware parallelism parameters contribute to power draw, or how these relationships generalize across device generations.

This thesis addresses this gap through the design and evaluation of an automated measurement framework targeting weight-stationary convolution layer implementations. The study is guided by the following research questions:

+ How does the active power draw of a weight-stationary @fpga convolution layer scale with its parallelism parameters ($P_"in"$, $P_"out"$, $P_"spatial"$), and are these relationships consistent across device families?
+ What effect does asymmetry between input-channel and output-channel parallelism have on power consumption?
+ How do specialised operating modes — specifically skipcenter and @dsp multipumping — affect measured power draw relative to baseline configurations?

== Engineering Goal

To answer these questions, this thesis develops an automated measurement framework built on the hardware components of the @nada framework @KKS24. The framework takes user-defined convolution layer specifications, generates all feasible hardware permutations within device resource constraints, and automatically deploys and measures each configuration on certified @fpga devices. The measurement target is the differential active power $Delta P = P_"active" - P_"idle"$, isolating the convolution layer's contribution to device power draw from static and baseline consumption.

The framework automates the full pipeline from layer specification to processed measurement results, enabling consistent and reproducible characterization across configurations without manual intervention. It supports two @fpga device families — Intel Arria 10 and Intel Agilex 7 — and accommodates operating mode variants including inference-only execution, skipcenter, and @dsp multipumping. Configurations are derived from convolution layers extracted from widely used @dnn model libraries, ensuring that the measured parameter space reflects realistic deployment workloads.

== Contributions

This thesis makes the following contributions:

- *Automated measurement framework*: An end-to-end pipeline for synthesizing, deploying, and measuring weight-stationary @fpga convolution layer configurations, integrating hardware generation, @cicd control, and telemetry collection.

- *Empirical characterization dataset*: Measurements of 1440 baseline configurations across Arria 10 and Agilex 7, together with operating mode evaluations on a subset of Arria 10 configurations, providing a structured dataset of $Delta P$ values across the explored parameter space.

- *Parallelism asymmetry analysis*: Quantification of the effect of $P_"in"$/$P_"out"$ imbalance on power draw, including a weighted asymmetry metric $hat(alpha)$ capturing both the direction and magnitude of channel parallelism asymmetry.

- *Spatial parallelism scaling*: Characterization of the relationship between $P_"spatial"$ and $Delta P$, demonstrating near-linear scaling on Arria 10 (mean $R^2 = 0.993$) and moderately linear scaling on Agilex 7 (mean $R^2 = 0.864$).

- *Operating mode characterization*: Empirical quantification of skipcenter ($-58.2%$ mean $Delta P$ reduction) and @dsp multipumping ($+20.1%$ mean overhead) relative to baseline configurations on Arria 10.