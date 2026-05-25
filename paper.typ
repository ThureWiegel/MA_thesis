= Introduction <sec-introduction>
- set stage, cnn widely used
- fpga as accelerator interesting -> energy efficient, betw. CPU/GPU
- research primarily troughput/performance focussed, inference focussed
  - layer level characterization missing
- engineering/research goals: 
  - framework for automated layer level measurments
  - characterize representative layers
  - validate findings in network level tests using NADA

= Background <sec-background>
- deep cnn architectures
  - Trainging vs inference
  - conv operation
    - explain components i.e. kernel, spatial, channels
- fpga?
- fpga and hardware mapping
  - explain par factors
     - how work in nada framework/this approach
  
- fpga cnn accelerators
- research gap

= Framework Design <sec-framework>
- framework overview, control
  - cicd, layer definitions given, automated generation, synthesis, testing, collection...
  - control over tests: opmodes, granularity, flags, time, frequency
- Hardware components
  - nada layer, toplevel
  - rng

- measurement
  - infrastrucutre
    - 3 Arria10, 2 Agilex 7
  - measurement flow
    - stages and timing
  - sampling
    - sampling rationale (analytical approach, "most common Conv in pop frameworks...")
  - num tests/device, 

= Results <sec-results>
- telemetry data, sampling rates, jitter
- general results, measurement validity
- parallelism scaling
- opmodes

= Network Level validation <sec-network>
- overview rework nada, penalty introduction
- network level results, comparison against default planning

= Conclusion