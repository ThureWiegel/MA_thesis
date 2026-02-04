# A Framework for Automated Energy Measurements of Convolution Layers implemented on FPGAs

1. Abstract

2. Introduction
- Overview & motivation
- Problem Statement & Research Questions
- Engineering goal (measuring framework)
- Contributions

3. Theoretical Background
- CNN inner workings
- Convolution operations
- FPGA inner workings (dsp <-> bram)
- Spinal HDL quick introduction
- Energy & performance metrics on FPGAs

4. Related Work
- NN Accelerators (vs gen purpose hardware)
- FPGA as NN Accelerator (approaches, optimizations)
- Power Measurement in FPGA Accelerators, efficiency gains
- (Most) Common model structures
- NADA

5. Measurement Framework Description
- Intro / Overview
- Hardware Components
     - Conv layer
     - Aux components (rng, toplevel)
     - Config / CCI interface
- Framework control
    - external interfaces
    - internal control
- Measurement infrastructure
- Measurement Flow
- Hardware setup
    - devices
    - device access and control

6. Measurement Methodology
- Overview and Study design
- Parameter space
    - Tunable params
        - Conv / hardware params
    - Constraint params
- Model extraction
- Layer importance Analysis
    - Statistical analysis to find most important models
- Experimental Design
    - Generics Variations → parallelizations
- Measurement Procedure
- Data processing
    - Metrics
    - Cleaning
- Data validity
    - limitations
    - errors

7. Measurement Results
- Data Results
- Data Discussion (quality, outliers etc.)

8. (Backwards Implementation)
- Adding learnings back into NADA planner/solver
- Showing efficiency improvements in solver / power usage estimation vs. reality (improvements prediction vs reality)

9. Discussion

10. Future Work

11. Conclusion