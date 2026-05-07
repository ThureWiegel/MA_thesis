= Abstract

- thesis looks at @cnn execution on @fpga
- more specifically, looks at concolution layers as these are most computationally intensive and have regular structure
- convolution layers are well-suited to parallelism on dedicated hardware accelerators, many approaches exist for accelerating @cnn on @fpga
- Current reasearch focus is on optimizing entiure networks and on troughput optimization

- objective of thesis is to design and implement and evaluate a framework for automated layer characteriziation and benchmarking on @fpga
- find and characterize layer geometries and parameters that are particularly energy efficient

- framework includes hardware components, such as layer implementaion, aux rngs and control logic, cicd pipeline for automated generation, synthesis, deployment and measurement, and data collection and analysis tools

- to characterize conv layers, representative sets of layers extracted and tested across range of parallelism and operating modes, with a focus on energy efficiency

- results show framework can sucessfully and reliably generate, synthesize and measure across a wide range of configurations and different @fpga device families
- Absolute Left/Channel parallelism asymmetry and spatial parallelism have negligible imapact on energy efficienct, while right channel parallelism dominant configurations require 5-6% more energy per frame on average. 
- Multipumping and center masking evaluated, show 25% increase and 10.9% decrease of per frame energy respectively 