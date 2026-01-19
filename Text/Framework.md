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

- $ frames = fclk / cpf \times time $

where $fclk$ is the layers operaitng frequency and $cpf$ the theoretical cycles per frame metric of the current configuration. The completion signal allow the measurement infrastructure to precisely determine the active computation phase, excluding idle or configuration overhead from power measurements.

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


840 words 


#### Measurment Infrastructure
The foundation of the power measurement framework is the measurement client. It is responsible for sequencing tests, managing device connections, provisioning configuration and control signals, and collecting and storing measurement results in a reproducible manner. By centralizing these responsibilities, the framework decouples experiment control from specific board hardware and the underlying CI and framework management infrastructure.

As outlined in the previous section, the hardware test stage is triggered once synthesis completes, with every individual layer configuration defined in the manifest generating its own measurement client instance. During testing, each instance establishes a connection to a designated FPGA device and subscribes to its accompanying telemetry data stream. Once a stable connection is established, two parallel subprocesses are started: one controls the hardware tests via the command/control interface, while the other continuously samples power and status data from the telemetry stream’s MQTT interface (at approximately 60 Hz). For each configuration, the corresponding bitstream generated in the synthesis pipeline is flashed onto the device, after which the measurement client uses the CCI to configure the layer for testing and synchronize the relevant start/stop with the MQTT listener. This tight coupling of control and telemetry ensures nuanced control over which computaion and idle phases are captured in the recorded power data. 




#### Measurment Flow
