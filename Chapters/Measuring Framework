Measuring Framework description

##### Chapter overview

1. Top level overview (what components, interfaces (data types/flow)) (e.g. parallel measurments/control)
2. Layer hw component
3. RNG hw component
4. Framework setup overview (in depth data flow, looping, batching)
5. CI flow
6. measurement client (mqtt etc) setup
7. Actual layer testing, in depth control flow -> measuring control
8. Physical FPGA hardware setup (rack mount, switch connection, working-group control interface)

##### In-depth Chapter overview

1. Top level overview
- major components
- Data/control flow
- Capabilities (parallel measurements, )
- software - hardware interface (CCI)

2. HW components
- Conv Layer
    - configurability
    - control/signals

- Aux components
    - shift RNG
        - control/signals
        - considerations
    - Toplevel wrapper (interfaces, memory control etc)

3. Framework control/setup
- Parameter input into CI (commits, .json)
- Batching
- parallel synthesis, sequential tests
- Failure handling
- getting data out of CI

4. CI setup
- why CI
- Manual input vs automation

5. Measurement Infrastructure
- Measurment client
- MQTT data (sampling rate)
- Hardware interface (start/stop signals)

6. Measurement FLow
- Test sequences
- Warmup, baseline measurments
- measurement window/length

7. Hardware setup
- Devices used
- Device integration (network setup)
- Group device control (sessions etc)

##### Component Overview

Framwork Overview
- Take description of conv layer -> generate individual layer configurations -> generate hdl from configs -> synthesize hdl -> run on device tests -> collect results

1. layer description
- json format, takes basic conf descriptors: kernel size window size, padding, stride, ...
- json controls test setup: time and frequency
- Framework/Nada specific parameters: parallelism, multipumping, inference only, ...
- Each entry as individual model, different models possible at once
- Constraints/Filters for config generation


2. generate layers
- Generator function that returns all viable commbinations for described layer
- Filters applied, set exact parallelism factors, set max cpf to find higher hardware utilization -> also allows to find min cpf variation
- parallelism variations (hardware utilization)


3. generate hdl
- generation for all configs centralized, since fast
- spinalHDL generates verilog files, generates relevant IP cores
- configured quartus project files


4. synthesize hdl -> flashable bitstreams
- synthesis of hdl decentralized, batched, since slow
- QPF files are compiled using quartus shell commands
- Full test suite including timing checks and optimizations
- .sof files exported


5. run test on device
- All bitstreams/device collected
- fpga session established for suitable devices
- parallel execution of loggin and test control
    - logging via mqtt measurement framework (~60hz)
- hw test for all devices sequential
    - warmup before each test
    - baseline measurements before each test
    - last 60s of test valid to account for heatsoak (resistance heating, transistor leaks)
- measurement control sends start signal and listens to fpga finish signal, starts/stops measurement accordingly


6. collect results
- once all tests are finished -> all files stored as artifacts
- collection script extracts data points from raw mqtt return, preliminary stats for each device
- processing script for further in depth analysis

#####