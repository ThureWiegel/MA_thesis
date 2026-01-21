### Measurement Framework

Characterizing the energy efficiency of FPGA based neural network implementations requires systematic evaluation across diverse architectural configurations and operating conditions. Manual synthesis, deployment, and measurement of individual layer variants is both time-intensive and prone to inconsistencies in experimental conditions. To address these challenges, this chapter presents an automated measurement framework that integrates hardware generation, synthesis, and power characterization into a unified CI/CD infrastructure.

The framework automates the testing process. Layer specifications provided by the user are transformed into synthesizable hardware designs, compiled, and deployed to certified FPGA devices for measurement. This approach enables consistent and reproducible characterization of how architectural and algorithmic parameters influence energy efficiency during convolution.

This chapter examines the framework's hardware components, control infrastructure, measurement protocols, and test execution flow. Fig 1 illustrates the end-to-end architecture and data flow within the framework.

 -- Fig 1: Architecture Overview


#### Hardware Components
The measurement framework employs a set of parametric hardware components implementing a convolution layer together with the required in-hardware support logic. All components are implemented in SpinalHDL and instantiated during the generation of individual layer configurations.

##### Convolution Layer Implementation
The convolution layer serves as the primary computational unit under test. Within the bounds of available hardware resources, the design is fully parameterized, supporting variation in input image size, kernel dimensions ($k_h \times k_w$), stride, padding, input and output channel counts, and hardware parallelism factors. The design supports 2× DSP multipumping via a dedicated clock domain and an inference-only operating mode in which frame completion depends solely on forward outputs. Backward computations and their outputs are intentionally omitted; each test isolates forward inference to ensure deterministic measurement conditions. This level of parameterization enables a single hardware template to realize a wide range of convolution configurations without structural changes.

##### Auxiliary Components
In-hardware random number generators are used to provide repeatable and realistic conditions for the convolution layer to operate in. Linear-feedback shift register (LFSR) based XORshift random number generators are used to fill the layers kernel parameters and provide the necessary forward and backward pixel data to perform convolution calculations. 
The random number generators provides 32-bit floating point values and has two operating modes which are set at compile time, allowing for either fully randomized numbers or changes limited to only the floating numbers mantissa, constraining the spread of the output. Each generators seed is derived from a master seed, with an offset to decorrelate their outputs
While this creates a small hardware overhead it removes the need to communicate with the fpga directly during testing, removing potential bandwidth limitations for large layer configurations and speeding up calculations due to avoiding added network latency.

##### Configuration and Control Interface
The hardware exposes a minimal Command/Control Interface (CCI) to synchronize execution with the external measurement system. The interface accepts:

- a seed value to initialize parameter and data generation
- a strategy value that controls the randomization mode
- a start signal that triggers caluclations
- a completion signal that triggers once calculations are complete

After a seed value is received, kernel element values are generated and image data generators are primed. Once a valid start signal is received, the convolution layer begins execution. The required number of frames to be processed by the layer is determined as a function of the configured execution time:

- $ frames = f_{clk} / cpf \times time  $

where $f_{clk}$ is the layers operaitng frequency and $cpf$ the theoretical cycles per frame metric of the current configuration. The completion signal allow the measurement infrastructure to precisely determine the active computation phase, excluding idle or configuration overhead from power measurements.

A toplevel handles the boards network and monitoring as well as memory arbitration. It provisions an Ethernet/MAC interface for communication, a UDP control and monitoring protocol, handles the CCI interface and provides the necessary clock domains for the layer to operate in (including the multipumping and ethernet clock). The setup is able to adapt to different different hardware and network components and will change its configuration accordingly.





#### Framework Control
The measurement framework runs on dedicated GitLab CI/CD infrastructure to offload computation and to enable the use of distributed hardware for parallel synthesis operations. A parent jobs generates hardware projects according to provided layer configurations, after which a child pipeline is triggered that synthesizes, flashes and measures individual permutations, with a focus on consistant conditions and comparability

##### External interfaces
Layer configurations are presented to the CI via a JSON manifest containing named convolution layers with all relevant hyperparameters, layer operating mode flags and optional filters. The measuring process is started by setting a CI variable denoting the number of samples/permutations per layer. Once the pipeline starts, interaction is constaraint to these inputs and to the retrieval of result artifacts once all tests have been completed.
Artifacts collect testing results and present them as easily parsable time series data. They also contain snapshots of the synthesis process to facilitate local testing and auditing should individual layer configurations behave anomalously.

##### Internal Control
During project file generation, layer permutations are produced according to resource and filter constraints and corresponding synthesis jobs are created. Due to interal Gitlab CI limitations and to reduce the impact on runner capacity, synthesis jobs are batched together should their total number per pipeline exceed 40, with excess operations being processed sequentially as part of the same job.
Following the synthesis, a hardware test stage is triggered, processing the generated bitsreams sequentially on a designated device. This avoids configurations for the same layer being tested on different FPGA's, which might introduce hardware related variability and make direct comparisons between configurations difficult. 
Hardware tests run on predetermined "good" FPGA boards and network interfaces selected via internal CI tags. These devices have been verified to produce reliable, consistent data, allowing for repucible and comparable measurements across various layer configurations and test runs.




#### Measurment Infrastructure
The foundation of the power measurement framework is the measurement client. It is responsible for sequencing tests, managing device connections, provisioning configuration and control signals, and collecting and storing measurement results in a reproducible manner. By centralizing these responsibilities, the framework decouples experiment control from specific board hardware and the underlying CI and framework management infrastructure.

As outlined in the previous section, the hardware test stage is triggered once synthesis completes, with every individual layer configuration defined in the manifest generating its own measurement client instance. During testing, each instance establishes a connection to a designated FPGA device and subscribes to its accompanying telemetry data stream. Once a stable connection is established, two parallel tasks are started: one controls the hardware tests via the command/control interface, while the other continuously samples power and status data from the telemetry stream’s MQTT interface (sampling at approximately 60 Hz). For each configuration, the corresponding bitstream generated in the synthesis pipeline is flashed onto the device, after which the measurement client uses the CCI to configure the layer for testing and synchronize the relevant start/stop with the MQTT listener. This tight coupling of control and telemetry tasks ensures nuanced authority over which computaion and idle phases are captured in the recorded power data. 

The following section details the measurement flow in more detail, including individual phases and considerations around testing and infrastructure limitations.

<!-- TODO get more hardware specific here?!? finish signal listening etc, seed and strategy values? -->




#### Measurment Flow
The measurmeent framework is configured to test layer configurations sequentially, with each configured layer being assigned and locked into a single device. Multiple devices can perform testing in parallel should sufficeint hardware resources be available. For each device, the order of layer configurations is randomized and all tests are run with comparable durations and baseline conditions to enable meaningful comparisons across configurations.

Each test is divided into distinct phases: flashing, warm‑up, baseline measurement and active measurement. Once the connection with an available device has been established, a configurations bitstream is flashed onto it. Once flashed, an initial warm‑up phase is executed to bring the device into a thermally stable operating range and allow for limited heat-soak. The first warm‑up in a test sequernce is configured longer to account for the device potentially completely cooled down, thereby reducing drift in subsequent runs. For later configurations on the same device, shorter warm‑up periods are sufficient, as the device temperature remains closer to a steady state and pauses between tests are short enough to prevent complete heat transfer away from the device.

Following warm‑up, a baseline (idle) measurement is taken. For each configuration, the device is kept idle for approximately 60 seconds while the measurement client records power values from the telemetry stream. This baseline is later used to calulate the impact different layer configrurations have on the power increase and to detect anomalous operating conditions. At the end of the baseline phase, the client sends a 32 bit seed value and sets the random number generation strategy via the CCI and issues a start signal to initiate the actual computation.

The duration of the active test phase is configured per layer in the JSON manifest and is expressed in seconds. During this period, the client continuously records power and status data while monitoring the finish signal returned by the hardware. Once the finish signal is received, the client stops the measurement, terminates the connection for the current configuration, and proceeds to flash the next bitstream to the device. Testing usually usually rtanges from 120 seconds to 240 seconds. Longer test durations are generally preferred because they improve statistical robustness and allow the system to remain in a thermally stable region. This has to be balance with an increase in data volume and post‑processing time. For regular layer testing, only the last 30 seconds of each test are considered in the analysis. 


#### Hardware Setup

The measurement framework operates on a dedicated FPGA cluster with centralized infrastructure, cooling, and network connectivity. All devices are housed within a temperature-controlled server rack to maintain consistent thermal conditions during testing. The cluster comprises two distinct FPGA platforms, each offering different computational capabilities and resource allocations.

##### Device Specifications

The framework utilizes two classes of FPGA boards: the *Intel Arria 10 GX 1150* development board and the *BittWare IA-840F* featuring the Intel Agilex 7 FPGA SoC. While a total of 12 boards are available across both platforms, only a subset has been certified for measurement purposes. Boards are classified as "good" based on their ability to produce consistent, reproducible power measurements across multiple test runs. This certification process identified 3 reliable Arria 10 boards (from 8 total) and 3 reliable Agilex 7 boards (from 4 total). All reported measurements are exclusively obtained from these certified devices to ensure data validity and comparability.

| Specification | Arria 10 GX 1150 | BittWare IA-840F |
| :--- | :---: | :---: |
| Available devices (total/certified) | 8 / 3 | 4 / 3 |
| DSP blocks (total/available) | 1,515 / 1,212 | 8,528 / 6,822 |
| $f_{\text{max}}$ (MHz) | 383 | 579 |
| $f_{\text{test}}$ (MHz) | 150 | 200 |
| Network interface | 40GbE | 100GbE |
| Network infrastructure | 100GbE switch | 400GbE switch |

**Table 1**: FPGA platform specifications and infrastructure configuration.

Here, the $f_{\text{max}}$ parameter denotes the theoretical maximum operating frequency for DSP blocks as specified by the manufacturer, while $f_{\text{test}}$ represents the base clock frequency configured during testing. The latter includes headroom to accommodate a 2× multipumping clock domain, allowing for doubling of the computational throughput without exceeding the physical limitations of the DSP blocks. The number of DSP blocks available for convolution layer instantiation is constrained to 80% of the device's total DSP resources, accounting for overhead from auxiliary framework components.

##### Device Access and Control

Hardware test processes gain exclusive access to individual boards through a session-based allocation mechanism. The CI runner initiates a hardware session by specifying the required FPGA and network device identifiers, along with optional tags that denote specific networking capabilities or certification status. This tagging system ensures that only validated devices are selected for measurement tasks, thereby maintaining consistency across all experimental runs. The centralized network topology enables simultaneous access to multiple boards, facilitating parallel synthesis operations while maintaining sequential testing on individual devices to eliminate cross-configuration interference.
