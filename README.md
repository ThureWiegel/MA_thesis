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
- Software Stack
    - CI setup
- Layer testing (layer generation, hardware RNG)
- Measuring
    - Measuring Client Hardware Setup
        - Measurement Validation
            - Arria: prev Work (Jan)
            - Agilex: On-chip diagnostics (Intel)

- Hardware Setup
    - Arria10, Agilex7

6. Measurement Methodology
- Workload Definition
    - Extraction of models
    - Keras Applications ONNX export (for ImageNet (224x224x3))
    - Torchvision model ONNX export (for ImageNet (224x224x3))
    - State-of-the-art models (?)

- Range of Measurements
    - Kernel Size
    - Input/Output Channels
    - Frequency
    - Inference
    - Multipumping
    - Skipcenter (?)

- Statistical Analysis
    - Statistical analysis to find most important models

- Experimental Design
    - Generics Variations → parallelizations
    - "Layer hardware test" workflow

7. Measurement Results
- Data Results
- Data Discussion (quality, outliers etc.)

8. (Backwards Implementation)
- Adding learnings back into NADA planner/solver
- Showing efficiency improvements in solver / power usage estimation vs. reality (improvements prediction vs reality)

9. Discussion

10. Future Work

11. Conclusion