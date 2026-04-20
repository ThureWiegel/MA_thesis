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
    - On-Chip Memory
    - Parallelism, Pipelining, and Resource Tradeoffs
- 3.3 SpinalHDL
    - Parametric Hardware Generation
    - Role in This Framework
- 3.4 Hardware Mapping
    - Parallelism Dimensions and Resource Costs
    - On-Chip Memory and Tiling
- 3.5 Power and Energy
    - Static Power
    - Dynamic Power
    - Switching Activity and Data Movement
    - Measurement and Baseline Subtraction

4. Related Work
- 4.1 CNN Execution and Acceleration
- 4.2 FPGA Accelerators
- 4.3 NADA
- 4.4 Energy Characterization of FPGA Accelerators
- 4.5 Research Gap

5. Measurement Framework Description
- 5.1 Hardware Components
    - Convolution Layer Implementation
    - Adaptations of the NADA Framework
    - Random Number Generation
    - Configuration and Control Interface
- 5.2 Framework Control
    - External Interfaces
    - Internal Control
- 5.3 Measurement Infrastructure
- 5.4 Measurement Flow
- 5.5 Hardware Setup
    - Device Specifications
    - Device Access and Control
    - Limitations

6. Measurement Methodology
- 6.1 Parameter Space
    - Tunable params
        - Convolution params
        - Hardware params
    - Constrained params
- 6.2 Data Sources and Model Extraction
- 6.3 Layer Importance Analysis, Sample Rationale
    - Layer Set Preprocessing
    - Compute Cost Proxy
    - Memory Cost Proxy and Feasibility Filtering
    - Distributional Analysis of Feasible Layers
- 6.4 Experimental Design and Sample Selection
    - Design Rationale and Sampling Strategy
    - Test Configuration Design
    - Parameter Variation and Coverage
    - Configuration Generation and Parallelism Enumeration
    - Hardware Operating Parameters and Experimental Controls
- 6.5 Measurement Procedure
- 6.6 Data Processing and Metrics
- 6.7 Measurement Validity and Limitations

7. Measurement Results
- 7.1 General Results
    - Power Characteristics
    - DSP Utilisation Overhead
    - Measurement Repeatability
- 7.2 Left/Right Channel Parallelism Asymmetry
    - Overhead Distribution Across Asymmetry Range
    - Directional Asymmetry: Output-Channel Dominance
- 7.3 Spatial Parallelism Scaling
    - Linear Scaling with Spatial Parallelism
    - Slope Dependence on Channel Parallelism
- 7.4 Special Operating Modes
    - Skipcenter
    - Multipumping

8. (Backwards Implementation)
- 8.1 Adding learnings back into NADA planner/solver
- 8.2 Showing efficiency improvements in solver / power usage estimation vs. reality (improvements prediction vs reality)

9. Discussion

10. Future Work

11. Conclusion