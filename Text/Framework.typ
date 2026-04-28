#import "../dependencies.typ": *
#import "@preview/tablem:0.3.0": tablem, three-line-table
#import "@preview/algorithmic:1.0.7"
#import algorithmic: style-algorithm, algorithm-figure
#show: style-algorithm

= Measuring Framework <sec-framework>
Characterizing the energy efficiency of @fpga\-based neural network implementations requires systematic evaluation across diverse architectural configurations and operating conditions. Manual synthesis, deployment, and measurement of individual layer variants is both time-intensive and prone to inconsistencies in experimental conditions. To address these challenges, this chapter presents an automated measurement framework that integrates hardware design generation, synthesis, and power characterization for user-defined convolution layers using a unified @cicd infrastructure.

The framework automates the testing process. Layer specifications provided by the user are transformed into synthesizable hardware designs, compiled, and deployed to certified @fpga devices for measurement. This approach enables consistent and reproducible characterization of how architectural and algorithmic parameters influence energy efficiency during convolution.

This chapter examines the framework's hardware components, control infrastructure, measurement protocols, and test execution flow. @framefig illustrates the end-to-end architecture and data flow within the framework. It highlights the modular design that splits the measurement control client from the hardware generation pipeline, and the limited direct interaction between the framework and the @fpga devices during testing.

#figure(
  image("../Graphics/testDiagram.drawio.pdf", width: 90%),
  caption: [The measurement framework architecture]
) <framefig>
\
== Hardware Components
The measurement framework employs a set of parametric hardware components implementing a convolution layer together with the required in-hardware support logic. All components are implemented in SpinalHDL @SpH-doc @SpH-repo, where configuration parameters are elaborated into synthesizable @rtl for each layer permutation. In this thesis, SpinalHDL is used as a practical generation layer rather than as a separate research subject. The following sections describe the key hardware components and their role in the framework.

=== Convolution Layer Implementation
The convolutional layer hardware implementation serves as the primary DUT, with its implementation maximizing configurability while maintaining a consistent and reproducible hardware structure across a wide range of layer configurations.

The convolution layer's design allows full control over key architectural parameters such as input spatial dimensions, kernel size, stride, padding, and feature map counts. In addition, hardware-level parallelization strategies and special operating modes, such as multipumping and operating frequencies, can be configured to manage the layer's mapping to the @fpga hardware. This level of configurability allows a wide range of convolutional layer variants to be represented and systematically tested using a unified hardware design.

=== Adaptations of the NADA Framework
This framework is largely built on the @nada framework discussed in Chapter 3, with modifications and extensions to support the specific measurement goals of this study. In contrast to the work by @KKS24, this framework omits the extensive planning and training toolset present in the original @nada workflow and instead focuses on a manually configurable convolution layer together with dedicated measurement control.

The convolution layer's hardware mapping as defined in @nada is retained. The following components were newly implemented for this study: a custom control toplevel managing layer operation, memory arbitration, and communication with the measurement client; the @cci for synchronizing test execution; and the in-hardware @rng component for on-device image data and parameter generation. The custom toplevel is designed to be minimalistic and reusable by various layer implementations, exposing only the control signals required for synchronization with the measurement client and management of a layer's operation, as well as providing required image and parameter data streams, while omitting additional @nada features that are not relevant to the measurement process.\

=== Random Number Generation
In-hardware random number generators are used to generate random convolution parameters, forward-pass input pixel data, and backward-pass gradient data streams for convolution calculations. For this, Marsaglia's @lfsr based XORshift random number generator @Mar03 was chosen because of its relative implementation simplicity and output robustness. It operates on 32-bit floating point values and allows dynamic strategy changes via the @cci. The $"strategy"$ flag allows either fully randomized numbers or generation limited to the number's mantissa, constraining the spread of the output. The algorithm's pseudocode as implemented is provided in @algoRNG. The shift value triple chosen is $(5, 13, 6)$, as these values are pre-verified by Marsaglia. Each generator's seed is derived from the master seed received via @cci: the parameter generator uses the unshifted seed, while the forward and backward data generators are 8-bit left- and right-shifted, respectively to decorrelate their output sequences.
While there is some resource overhead associated with in-hardware @rng:pl, this implementation removes the need for direct data transfer to the @fpga during testing. In particular, this approach avoids sending host-generated pixel data, reducing potential bandwidth and latency limitations for large layer configurations and reduces non-DUT related transfer power consumption of the @fpga device.

#algorithm-figure(
  "Parallel Float Xorshift Generator",
  vstroke: .5pt + luma(200),
  {
    import algorithmic: *

    Procedure(
      "Generate-Random",
      ("seed", "strategy"),
      {


        While(
          $"active"$,
          {
              {
                IfElseChain(
                  $"strategy" eq "True"$,
                  {
                    Assign[$"randomNums"."mantissa"$][$"xorshift""(randomNums"."mantissa")$]
                  },
                  {
                    Assign[$"randomNums"$][$"xorshift""(randomNums")$]
                  }
                )
                Return[$"randomNums"$]
              }
            
          }
        )
      },
    )

    LineBreak

    Function(
      "xorshift",
      ("x"),
      {
        Assign[$x$][$x xor (x << 5)$]
        Assign[$x$][$x xor (x >> 13)$]
        Assign[$x$][$x xor (x << 6)$]
        Return[$x$]
      },
    )
  }
) <algoRNG>

=== Configuration and Control Interface <sec-cci>
The hardware exposes a minimal Command/Control Interface (@cci) to synchronize execution with the external measurement system. The interface accepts:

- a master seed value to initialize parameter and data generation
- a strategy value that controls the randomization mode
- a start signal that triggers calculations
- a completion signal that triggers once calculations are complete

The internal measurement procedure shown in @waveform is triggered once a seed value is received by the device (1), which is distributed to all instantiated @rng:pl. A random number generator begins filling the convolution layer's kernel parameters (2), after which the layer waits for the start signal (3). Once it is received, random number generators begin generating pixel and gradient data streams for the convolution layers forward and backward processing. Fully calculated frames are counted (4), with the required number of frames to be processed by the layer determined as a function of the configured execution time:

$
  "frames" = f_"clk" / "cpf" times "time"_"test"
$

where $f_"clk"$ is the layer's operating frequency and $"cpf"$ is the theoretical cycles-per-frame metric of the current configuration, derived as the maximum of the theoretical forward- and backward-pass cycles per frame, as these are processed sequentially in the current implementation:

$
  "cpf" = max("cpf"_"input", "cpf"_"output")
$

Once all frames have been processed, a completion flag (5) monitored by the measurement client is set. The completion signal allows the measurement infrastructure to precisely determine the end of the active computation phase, enabling targeted testing of the layer's power consumption during active and idle phases.

\
\

#figure(
  image("../Graphics/Annotated_waveform.png", width: 100%),
  caption: [
    Annotated layer calculation for 5 frames. The top block of signals represents the devices IO interface, the bottom block represents the internal control flow during testing.
  ],
)<waveform>\
\

A toplevel handles the board's networking and monitoring as well as memory arbitration. It provisions an Ethernet/MAC interface for communication, a @udp control and monitoring protocol, the @cci interface, and the necessary clock domains for the layer to operate in (including multipumping). The setup adapts to different hardware and network components by selecting the corresponding configuration.








== Framework Control
The measurement framework runs on dedicated GitLab @cicd infrastructure to offload computation and enable the use of distributed hardware for parallel synthesis operations. A parent job generates hardware projects according to the provided layer configurations, after which a child pipeline is triggered to synthesize, program, and measure individual permutations, with a focus on consistent conditions and comparability.

=== External interfaces
Layer configurations are presented to the @ci via a @json manifest containing named convolution layer definitions. Each entry specifies the layer geometry, hardware operating flags (*use_multipumping*, *inference_only*), and test duration and frequency. An optional top-level *filters* object can be used to further constrain the permutations generated for a given run. A representative manifest excerpt is provided in @appendixmanifest. The measuring process is started by setting a @ci variable denoting the number of samples/permutations per layer. Once the pipeline starts, interaction is constrained to these inputs and to the retrieval of result artifacts once all tests have been completed.
Artifacts collect testing results and present them as easily parsable time series data. They also contain snapshots of the synthesis process to facilitate local testing and auditing should individual layer configurations behave anomalously.

=== Internal Control
During project file generation, layer permutations are produced according to resource and filter constraints, and corresponding synthesis jobs are created. Due to internal GitLab @ci limitations on the number of allowed child jobs, and to reduce impact on runner availability, synthesis jobs are batched when their total number per pipeline exceeds 40, with excess synthesis operations processed sequentially within the same job.
Following synthesis, a hardware test stage is triggered, processing the generated bitstreams sequentially on a designated device.
Hardware tests run on a set of certified @fpga boards and network interfaces selected via internal @ci tags. These devices have been verified be programmed reliably and to produce consistent measurement data, allowing reproducible and comparable measurements across layer configurations and test runs.








== Measurement Infrastructure
The foundation of the power measurement framework is the measuring client. It is responsible for sequencing tests, managing device connections, provisioning configuration and control signals, and collecting and storing measurement results in a reproducible manner. By centralizing these responsibilities, the framework decouples experiment control from specific board hardware and the underlying @ci and framework management infrastructure.

The measurement infrastructure used in this study was originally developed as prior work within the research group. In this study, it is integrated into the automated @ci measurement workflow and adapted for per-configuration bitstream flashing, @cci\-based synchronization, and reproducible artifact generation.

As outlined in the previous section, the hardware test stage is triggered once synthesis completes, with every individual layer configuration defined in the manifest generating its own measurement client instance. During testing, each instance establishes a connection to a designated @fpga device and subscribes to its accompanying telemetry data stream. Once a stable connection is established, two parallel tasks are started: one controls the hardware tests via the @cci, while the other continuously samples power and status data from the telemetry stream's @mqtt interface. For each configuration, the corresponding bitstream generated in the synthesis pipeline is flashed onto the device, after which the measurement client uses the @cci to configure the layer for testing and synchronize the relevant start/stop with the @mqtt listener. This tight coupling of control and telemetry tasks ensures nuanced authority over which computation and idle phases are captured in the recorded power data.

//The following section details the measurement flow in more detail, including individual phases and considerations around testing and infrastructure limitations.









== Measurement Flow
The measuring client is configured to test layer configurations sequentially, with each configured layer being assigned and locked into a single device for the entire testing duration. Multiple devices can perform testing in parallel should sufficient hardware resources be available.

Each test is divided into distinct phases: flashing, passive warm-up, passive baseline measurement, and active measurement. The per-configuration flow is summarized in @fig-measurement-flow. Once the connection with an available device has been established, a configuration's bitstream is flashed onto it. Once flashed, an initial warm-up phase is executed to bring the device into a thermally stable operating range and allow for limited heat soak. The first warm-up in a test sequence is configured longer to account for a potentially fully cooled device, thereby reducing drift in subsequent runs. For later configurations on the same device, shorter warm-up periods are sufficient, as the device temperature remains closer to a steady state and pauses between tests are short enough to prevent complete heat transfer away from the device.

Following warm-up, a baseline (idle) measurement is taken. For each configuration, the device is first kept idle while the measurement client records power values from the telemetry stream. This baseline is later used to calculate the impact different layer configurations have on the power increase and to detect anomalous operating conditions. At the end of the baseline phase, the client sends a 32 bit seed value and generation strategy for the random number generators via the @cci and issues a start signal to initiate the actual computation.

The duration of the active test phase is configured per layer in the @json manifest and is expressed in seconds. During this period, the client continuously records power and status data while monitoring the finish signal returned by the hardware. Once the finish signal is received, the client stops the measurement, terminates the connection for the current configuration, and proceeds to flash the next bitstream to the device. The test duration is freely configurable, although longer test durations are preferred because they improve statistical robustness and allow the system to remain in a thermally stable region. 

This chapter focuses on the design and implementation of the measurement framework and underlying hardware. The concrete measurement parameters, including timings, measurement windows, and data-processing procedures used, are specified in the methodology chapter.

#figure(
  [Measurement flow figure placeholder. Replace with final flow diagram.],
  caption: [Per-configuration measurement flow and control handoff between client and device.]
) <fig-measurement-flow>
\





== Hardware Setup

The measurement framework operates on a dedicated @fpga cluster with centralized infrastructure, cooling, and network connectivity. All devices are housed within a temperature-controlled server rack to maintain consistent thermal conditions during testing. The cluster comprises two distinct @fpga platforms, each offering different computational and resource capabilities.

=== Device Specifications

The framework utilizes two classes of @fpga boards: the *Intel Arria 10 GX 1150* development board and the BittWare IA-840F featuring the *Intel Agilex 7* @fpga @soc. While a total of 12 boards are available across both platforms, only a subset has been certified for measurement purposes. Boards are classified as usable based on their ability to be flashed successfully for an indefinite number of tests and their ability to produce consistent and reproducible power measurements across multiple test runs. Certification for both device types mirrored full measurement runs, with a reduced number of permutations and a focus on high resource utilization. This certification process identified 3 reliable Arria 10 boards (from 8 total) and 2 reliable Agilex 7 boards (from 4 total). All reported measurements are exclusively obtained from these certified devices to ensure data validity and comparability. @tab:device-specs provides detailed specifications for both device classes.
\

#figure(
  table(
    columns: 3,
    align: (left, center, center),
    table.header(
      [*Specification*], [*Arria 10 GX 1150*], [*Agilex 7 IA-840F*]
    ),
    [Available devices (total/certified)], [8 / 3], [4 / 2],
    [Available M20K @bram blocks], [2313 (5.9 MB)], [12272 (31.4 MB)],
    [@dsp blocks], [1,515], [8,528],
    [$"DSP" f_"max" ("MHz")$], [383], [579],
    [$"DSP" f_"test" ("MHz")$], [150], [250],
  ),
  caption: [Device resource and @dsp frequency comparison between Arria 10 GX 1150 @IntA10 and Agilex 7 BittWare IA-840F @IntAgi7.]
) <tab:device-specs>
\
Here, the $f_"max"$ parameter denotes the theoretical maximum operating frequency for @dsp blocks as specified by the manufacturer, while $f_"test"$ represents the base clock frequency configured during testing. The latter includes headroom to accommodate a 2x multipumping clock domain, allowing for doubling of the computational throughput without exceeding the physical limitations of the @dsp blocks. The number of @dsp blocks available includes a safety margin set by the @nada framework of 300 blocks for Arria and 1000 blocks for Agilex.

=== Device Access and Control

Hardware test processes gain exclusive access to individual boards through a session-based allocation mechanism. The @ci runner initiates a hardware session by specifying the required @fpga and network device identifiers, along with optional tags that denote specific networking capabilities or certification status. This tagging system ensures that only certified devices are selected for measurement tasks, thereby maintaining consistency across all experimental runs. The centralized network topology enables simultaneous access to multiple boards, facilitating parallel synthesis operations while maintaining sequential testing on individual devices to eliminate cross-configuration interference.

=== Limitations

The framework's convolution layer implementation is built directly on the @nada hardware implementation, meaning that any constraints, assumptions, or architectural decisions present in @nada such as its supported layer geometries, data path widths, and memory organization are inherited by this study. Behavior or special configurations not supported by the underlying @nada layer cannot be tested without modifying its hardware implementation. The framework is further validated only for the two specific @fpga platforms described in this chapter, limiting portability to other device families without additional porting effort. Power measurements are obtained from board-level probes rather than on-chip probes, meaning per-component power attribution is not possible and idle board power must be subtracted as a proxy. Sequential testing on a single device per configuration eliminates cross-board variability but reduces overall measurement throughput, as synthesis and testing cannot be fully parallelized across configurations. Finally, the in-hardware @rng approach, while removing bandwidth bottlenecks, means that input data distributions are fixed to the chosen @lfsr strategy and cannot represent structured or real-world input distributions.
