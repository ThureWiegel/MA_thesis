# A Framework for Automated Energy Measurements of Convolution Layers implemented on FPGAs

1. Abstract

2. Introduction
- Overview & motivation
- Problem Statement & Research Questions
- Engineering goal (measuring framework)
- Contributions

3. Theoretical Background
- 3.1 Convolutional Neural Networks
    - The Convolution Operation
    - Kernel, Stride, Padding, and Output Dimensions
    - Feature Maps and Channel Depth
    - Forward Pass and Multiply-Accumulate Operations
    - Backward Pass and Training
    - Numerical Precision
- 3.2 FPGA Architecture
    - Programmable Logic: ALMs and Routing
    - DSP Blocks: MAC Units and Multipumping
    - On-Chip Memory: M20K Blocks
    - Spatial Parallelism, Pipelining, and Resource Tradeoffs
- 3.3 SpinalHDL
    - Parametric Hardware Generation
    - Role in This Framework
- 3.4 Hardware Mapping
    - Loop Tiling and Dataflow
    - Parallelism Dimensions
    - Memory Access Patterns and Energy
- 3.5 Power and Energy
    - Static Power
    - Dynamic Power
    - Switching Activity and Data Movement
    - Measurement and Baseline Subtraction

4. Related Work
- 4.1 CNN Accelerators
- 4.2 FPGA Accelerators
- 4.3 NADA
- 4.4 Power Measurement Methodologies
- 4.5 Research Gap

5. Measurement Framework Description
- 5.1 Intro / Overview
- 5.2 Hardware Components
    - Conv layer
    - Adaption from NADA
    - Aux components (rng, toplevel)
    - Config / CCI interface
- 5.3 Framework control
    - external interfaces
    - internal control
- 5.4 Measurement infrastructure
- 5.6 Measurement Flow
- 5.7 Hardware setup
    - devices
    - device access and control
- 5.8 Limitations

6. Measurement Methodology
- 6.1 Overview and Study design
- 6.2 Parameter space
    - Tunable params
        - Conv / hardware params
        - Hardware Params
    - Constraint params
- 6.3 Model extraction
- 6.4 Layer importance Analysis
    - Layer set processing
    - Compute proxy
    - Memory proxy
    - Statistical analysis to find most important models
- 6.5 Experimental Design
    - Design rationale, sampling strategy
    - Test config design
    - Generics Variations, coverage
    - Congig generation
    - Hardware op. parameters
- 6.6 Measurement Procedure
- 6.7 Data processing
    - Metrics
    - Cleaning
- 6.8 Data validity
    - limitations
    - errors

7. Measurement Results
- 7.1 Data Results
- 7.2 Data Discussion (quality, outliers etc.)

8. (Backwards Implementation)
- 8.1 Adding learnings back into NADA planner/solver
- 8.2 Showing efficiency improvements in solver / power usage estimation vs. reality (improvements prediction vs reality)

9. Discussion

10. Future Work

11. Conclusion