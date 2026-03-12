= Theoretical Background

== Convolutional Neural Networks Fundamentals
// ~2-3 pages
- convolution operation — formal mathematical definition as a sliding dot product over input feature maps, summation over input channels and spatial positions
- kernel, stride, padding — definitions and effect on output dimensions, include output dimension formula
- input/output channels and feature maps — what they represent, how channel depth grows through a network
- forward pass — inference computation flow, MAC operations as dominant arithmetic cost, why MACs are used as compute proxy
- backward pass and parameter updates — gradient computation, why it requires additional memory and compute vs inference-only mode (motivates inference-only operating mode)
- fixed-point vs floating-point — why FPGAs favour fixed-point, why implementation uses fp32 and resource implications

== FPGA Architecture
// ~2-3 pages
- programmable logic fundamentals — LUTs, registers, logic elements as basic building blocks
- DSP blocks — dedicated multiply-accumulate hardware, critical resource for CNN acceleration, DSP frequency and multipumping concept (2x clock frequency for double throughput, theoretical basis for operating mode)
- on-chip memory — BRAM/M20K SRAM blocks, capacity constraints, why memory is a binding constraint for large channel counts
- clock domains — multiple clock domains in FPGA design, why multipumping requires a separate clock domain
- parallelism and pipelining — how FPGAs exploit spatial parallelism differently from CPUs/GPUs, suitability for CNN acceleration
- resource constraints and tradeoffs — DSP vs memory vs logic tradeoffs, why parallelism is bounded by available resources

== SpinalHDL
// ~0.5-1 page
- what SpinalHDL is — hardware description language built on Scala, higher abstraction level than VHDL/Verilog
- parametric hardware generation — programmatic generation of hardware with configurable parameters, enables automated configuration generation in framework
- why SpinalHDL for this framework — connection to NADA, benefits for design space exploration

== Hardware Mapping
// ~3-4 pages
- the mapping problem — translating nested loop structure of convolution to spatial hardware
- loop tiling and dataflow — how convolution loops can be reordered and tiled, weight stationary vs output stationary vs row stationary dataflows and memory implications
- parallelism dimensions — input channel parallelism (P_in), output channel parallelism (P_out), spatial parallelism (P_spatial) as three axes for hardware parallelization, theoretical basis for constrained parameters
- parallelism factor tradeoffs — how increasing parallelism along one dimension affects DSP usage, memory requirements, and interactions between dimensions
- memory access patterns — how different parallelism strategies affect on-chip memory bandwidth and buffer requirements, connection between memory pressure and power
- ONNX as hardware-agnostic model representation — what ONNX is, graph representation of neural networks, why used for framework-agnostic layer extraction

== Power and Energy
// ~2 pages
- power vs energy distinction — instantaneous power vs energy as integral over time, why energy is more meaningful for comparing configurations with different execution times
- static power — leakage current, temperature dependence, forms constant baseline that must be subtracted (theoretical basis for baseline subtraction methodology)
- dynamic power — switching activity as dominant source, relationship to clock frequency, data toggle rate, and capacitance
- switching activity and data movement — why moving data through device consumes more power than compute alone, connection to memory access patterns and parallelism
- board-level vs on-chip power measurement — what board-level probes capture (total board power including static), what they miss (per-component attribution), why baseline subtraction is necessary
- power consumption modeling — analytical approaches briefly, why empirical measurement is necessary for accurate characterization
