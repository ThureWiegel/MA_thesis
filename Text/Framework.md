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





#### Framework Flow
The main control flow of the measuring framework is run inside a GitLab CI/CD job being run on external infrasstructure. This frees up resources and enables the use of more distributed hardware to optimize the steps necessary for hardware testing.

##### External interfaces
To the measurement process more consistent across tests and remove the users ability to modify parameters once testing has started, process access is limited to only input parameters and output artifacts. 
Layer configurations are presented to the CI via a commit containing a .json file. It contains individually named convolution layers with all relevant hyperparameters, as well as layer operating mode flags. Additional filters can also be included in the commit. The measuring process is started by defining the number of test samples for each layer as a gitlab variable, after which the processes outside control is locked. 
Once all tests have completed, measurement data can be extracted from the CI via artifacts. It is configured to aggregate data for all tests and presents them in easily parsable time series data. The artifacts also contain snapshots of the synthesis and building steps outlined below to facilitate local testing and debugging should individual layer configurations prove anomalous.

##### Internal Control
The automated step of the framework is the project file generation. Here, differing layer configurations are found and Quartus project files generated from the SpinalHDL hardware definition. This happens sequentially for each individual layer defined, with the number of varying configurations being determined by the number of samples. Once all relevant files have been generated, they can be synthesized and tested.
For this, CI child are spawned automatically and parameterized. Each defined layer variation spawns jobs according to the number of defined permutations as well as a singular testing job. Because of internal gitlab behaviour that limits the number of child jobs to 50, synthesis jobs are batched together should the total number of jobs exceed 40. 
Once all spawned synthesis jobs for a given device have finished processing, the hardware test job is automatically triggered, collecting the layers bitsreams and performing the actual flashing and measuring. Whilst the synthesis was split to happen in parallel, mainly due to the availability of multiple synthesis servers and to reduce the time needed for this step, the tests happen sequentially on a specific device. This avoids configurations for the same layer being tested on different FPGA's, which might introduce hardware related variability and make direct comparisons between configurations difficult. The testing script is configured to ingore synthesis jobs marked as "failed" in the CI, allowing for partial tests should some specific hardware configuration fail to synthesize.

