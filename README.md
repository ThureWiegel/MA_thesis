# A Framework for Automated Energy Measurements of Convolution Layers implemented on FPGAs

1. Abstract

2. Introduction
- Overview & motivation
- Problem Statement & Research Questions
- Engineering goal (measuring framework)
- Contributions

3. Theoretical Background
- CNN Fundamentals
- FPGA fundamentals
- Hardware mapping
- Power / Energy

4. Related Work
- CNN accelerators
- FPGA accelerators
- NADA
- Power Measurement in FPGA Accelerators, efficiency gains
- Research Gap

5. Measurement Framework Description
- Intro / Overview
- Hardware Components
    - Conv layer
    - Adaption from NADA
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
- Limitations

6. Measurement Methodology
- Overview and Study design
- Parameter space
    - Tunable params
        - Conv / hardware params
        - Hardware Params
    - Constraint params
- Model extraction
- Layer importance Analysis
    - Layer set processing
    - Compute proxy
    - Memory proxy
    - Statistical analysis to find most important models
- Experimental Design
    - Design rationale, sampling strategy
    - Test config design
    - Generics Variations, coverage
    - Congig generation
    - Hardware op. parameters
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