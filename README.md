# MA Thesis Structure

## Abstract

## Introduction
- Overview & motivation
- Problem Statement & Research Questions
- Engineering goal (measuring framework)
- Contributions

## Theoretical Background
- CNN inner workings
- Convolution operations
- FPGA inner workings (dsp <-> bram)
- Spinal HDL quick introduction
- Energy & performance metrics on FPGAs

## Related Work
- NN Accelerators (vs gen purpose hardware)
- FPGA as NN Accelerator (approaches, optimizations)
- Power Measurement in FPGA Accelerators, efficiency gains
- (Most) Common model structures
- NADA

## Measurement Framework Description
### Software Stack
    - CI setup
### Layer testing (layer generation, hardware RNG)
### Measuring
    - Measuring Client Hardware Setup
        - Measurement Validation
            - Arria: prev Work (Jan)
            - Agilex: On-chip diagnostics (Intel)

### Hardware Setup
    - Arria10, Agilex7

## Measurement Methodology
### Workload Definition
    - Extraction of models
    - Keras Applications ONNX export (for ImageNet (224x224x3))
    - Torchvision model ONNX export (for ImageNet (224x224x3))
    - State-of-the-art models (?)

### Range of Measurements
    - Kernel Size
    - Input/Output Channels
    - Frequency
    - Inference
    - Multipumping
    - Skipcenter (?)

### Statistical Analysis
    - Statistical analysis to find most important models

### Experimental Design
    - Generics Variations → parallelizations
    - "Layer hardware test" workflow

## Measurement Results
- Data Results
- Data Discussion (quality, outliers etc.)

## (Backwards Implementation)
- Adding learnings back into NADA planner/solver
- Showing efficiency improvements in solver / power usage estimation vs. reality (improvements prediction vs reality)

## Discussion

## Future Work

## Conclusion