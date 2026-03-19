= Theoretical Background

== Convolutional Neural Networks

@cnn are a class of deep neural networks designed primarily for data with an explicit spatial structure, most notably two-dimensional images. Their architecture is shaped by two core inductive biases: _local connectivity_, meaning each neuron processes only a spatially limited region of its input, and _weight sharing_, meaning the same learned kernel is applied at every spatial position. Relative to a fully connected layer over the same spatial extent, these properties greatly reduce the number of trainable parameters and induce approximate translation _equivariance_ in the learned representations @GBC16. Since the introduction of LeNet @LBBH98 and the large-scale image-recognition breakthrough achieved by AlexNet @KSH12, @cnn:pl have become the dominant backbone of modern computer vision and are now used in applications ranging from medical imaging to autonomous driving @LBH15.

In this thesis context, @cnn:pl are considered in two phases. During *training*, model parameters are adjusted iteratively to minimise a loss function computed over labelled examples. During *inference*, a model with fixed, already-trained weights is applied to new inputs to produce predictions. The two phases impose very different computational and memory demands, as discussed in the subsections below.

From a hardware perspective, @cnn workloads are particularly attractive because their computation is highly regular. The same multiply-accumulate pattern is repeated across spatial positions and channels, the layer structure is fixed during inference, and memory accesses follow predictable strides determined by the layer geometry. This regularity makes @cnn:pl well suited to spatial parallelism on dedicated *hardware accelerators* - devices designed to execute a specific class of operations efficiently, in contrast to general-purpose processors. FPGAs are one such accelerator class, as they can be configured to implement a parallel MAC array tailored to a given layer's dimensions @B24 @NVSM17. This hardware-centric view motivates the treatment adopted throughout this thesis.

// [FIGURE: Schematic of a CNN pipeline — input image → conv layers → feature maps → output, showing the progression of feature map depth and spatial reduction through the network.]

=== The Convolution Operation

The central computational primitive in a CNN is the discrete convolution, or more precisely the cross-correlation operation used in most deep-learning implementations @GBC16. A convolutional layer takes an input volume with $C_"in"$ channels and applies $C_"out"$ independent sets of learnable kernels of spatial size $k_h times k_w$. For zero-padded input $x^"pad"$, the output feature map for channel $c_"out"$ at spatial position $(i, j)$ is:

$
y_(c_"out")[i, j] = sum_(c=0)^(C_"in" - 1) sum_(m=0)^(k_h - 1) sum_(n=0)^(k_w - 1) x^"pad"_c[i dot S + m, j dot S + n] dot w_(c_"out", c)[m, n]
$

where $S$ is the stride. Applying all $C_"out"$ kernel sets produces an output volume of shape $H_"out" times W_"out" times C_"out"$, in which each output channel represents the spatial activation map of one learned filter @LBBH98 @GBC16.

=== Kernel, Stride, Padding, and Output Dimensions

Three hyperparameters govern the spatial relationship between input and output feature maps: the kernel size $(k_h, k_w)$, stride $S$, and padding $P$. Smaller kernels such as $3 times 3$ dominate many modern architectures because stacking several small kernels yields a larger effective receptive field at lower parameter cost than a single large kernel @HZRS16. Padding adds values around the input boundary, most commonly zeros, to control output size independently of kernel size; alternative schemes such as replicate or reflection padding are also used in some settings. For a square kernel $k_h = k_w = k$ and symmetric padding, the output spatial dimensions are:

$
H_"out" = floor((H_"in" - k + 2P) / S) + 1, quad W_"out" = floor((W_"in" - k + 2P) / S) + 1
$

With same-padding ($P = (k - 1)/2$, $S = 1$ for odd $k$), the spatial resolution is preserved so that $H_"out" = H_"in"$ and $W_"out" = W_"in"$. Preserving spatial resolution in this way is common in modern CNN architectures (as shown in Chapter 5).

=== Feature Maps and Channel Depth

The output of a convolutional layer, often referred to as a feature-map volume, contains $C_"out"$ channels, each capturing the response of one learned filter across all spatial positions. As data passes through successive layers, spatial resolution often decreases while channel depth increases. Early layers typically respond to low-level structures such as edges, corners, and colour gradients, whereas deeper layers capture increasingly abstract and semantically meaningful patterns @GBC16. This progression from local low-level features to high-level representations is one of the defining characteristics of @cnn:pl.

Channel depth can also be manipulated independently of spatial processing. A $1 times 1$ _pointwise convolution_ performs a learned linear combination across channels without extending the receptive field spatially, and is widely used in efficient architectures such as MobileNet to expand or compress the channel dimension at low computational cost relative to larger spatial kernels @HZRS16b.

// [FIGURE: Feature map evolution — shrinking H×W, growing C_out — across network depth.]

=== Forward Pass and Multiply-Accumulate Operations

During inference, the dominant arithmetic operation is the multiply-accumulate: one activation is multiplied by one weight and added to a running partial sum. Summed over all spatial positions, input channels, and output channels, the total MAC count for a single convolutional layer is:

$
"MACs"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

MAC operations account for the overwhelming majority of arithmetic work in CNN inference. For example, in VGG-19, convolutional layers account for more than 90% of the total operations @SZ15. This dominance motivates the use of MAC count as a hardware-agnostic proxy for computational cost @GBC16 and underlies the $"MacOps"$ metric used later in this thesis.

In software libraries, convolution is often lowered to matrix multiplication using the im2col transformation, which reshapes each receptive field into a column vector so that all output channels can be computed through a general matrix multiply (GEMM) @CPS06. This approach is highly effective on CPUs and GPUs, but it increases temporary memory traffic through data duplication and is therefore not the mapping strategy used in the @fpga accelerator studied here.

=== Backward Pass and Training

Training requires computing gradients of a loss function with respect to both activations and weights via backpropagation @RHW86. This process requires storing intermediate activations from the forward pass and evaluating additional convolution-like gradient operations in reverse. As a result, training imposes substantially greater compute and memory demands than inference alone, commonly several times higher than the arithmetic operations and correspondingly more memory traffic @GBC16 @KKS24 @KKS26. The convolutional layer implementation studied in this thesis supports both full training and inference-only operation. However, this thesis focuses exclusively on the *inference phase*: it reflects the primary deployment scenario of CNN accelerators, allows energy to be attributed cleanly to a single forward pass, and avoids gradient-storage and optimiser-state overhead as confounding variables in the measurements.

=== Numerical Precision

Hardware implementations of CNN inference commonly use reduced-precision formats such as INT8 or INT4 because fixed-point arithmetic offers higher throughput and lower energy per MAC operation than floating-point at the same silicon area @LGW21. At the extreme, binarized networks constrain both weights and activations to a single bit, replacing floating-point multiplications with XNOR--popcount operations and achieving very high throughput on dedicated hardware @Umu17. This framework uses 32-bit floating-point (fp32) throughout. The primary reason is that the framework is built upon the NADA SpinalHDL accelerator framework @KKS24 (introduced in @sec-spinalhdl), which operates natively in fp32; precision is therefore an inherited property of the underlying implementation rather than an independent design choice in this study. A secondary benefit is that fp32 eliminates quantisation as a confounding variable, so that measured energy differences between configurations can be attributed to architectural and parallelism effects alone.

Mixed-precision alternatives remain highly relevant. For example, using fp32 weights together with fixed-point activations has been shown to reduce both storage requirements and power consumption substantially relative to a full-fp32 implementation @Lai17. Such approaches are therefore an important direction for future work, but they are intentionally excluded from the present study to preserve comparability across all tested configurations. The resource implications of the fp32 design choice on the two target @fpga platforms are discussed in @sec-fpga-dsp.

== FPGA Architecture

Field-Programmable Gate Arrays (FPGAs) are reconfigurable integrated circuits whose logic function is defined after manufacture by programming a configuration bitstream. Unlike ASICs (fixed at fabrication) or CPUs (executing a fixed instruction set), an FPGA can be configured to implement any digital circuit within its resource budget, and reconfigured as requirements change @BB21. This flexibility carries an overhead: circuits realised from programmable logic alone are approximately $35 times$ larger and $4 times$ slower than equivalent ASIC implementations @BB21. Modern FPGAs partially compensate by embedding dedicated *hard blocks* — DSP multiplier-accumulators and block SRAM — which deliver near-ASIC efficiency for the specific operations they target. The combination of these hard blocks with the ability to exploit massive spatial parallelism makes FPGAs a compelling platform for CNN acceleration @B24, competitive with GPUs on energy efficiency even at floating-point precision @NVSM17.

// [FIGURE: FPGA resource hierarchy — LUT → ALM → LAB → device floorplan, with DSP blocks and M20K blocks called out as distinct hard blocks.]

=== Programmable Logic: ALMs and Routing <sec-fpga-alm>

Intel FPGAs organise programmable logic into *Adaptive Logic Modules* (ALMs). Each ALM contains an 8-input fracturable LUT — capable of implementing any 6-input boolean function, or two independent smaller functions simultaneously — paired with carry-chain adders and registers @BB21. Ten ALMs form a *Logic Array Block* (LAB) that shares local routing and clock signals. LABs tile the device alongside dedicated hard blocks, all connected by a programmable routing fabric; in typical FPGA designs this interconnect accounts for over 50% of both total fabric area and critical path delay @BB21, making routing the dominant bottleneck on achievable clock frequency and the primary concern at high resource utilisation.

=== DSP Blocks: MAC Units and Multipumping <sec-fpga-dsp>

FPGAs provide dedicated *DSP blocks* — pre-fabricated multiplier-accumulator units — for efficient MAC execution. Intel's variable-precision DSP blocks support configurable precision modes; in the standard dual $18 times 19$ mode used for CNN inference, one DSP block delivers two MAC operations per clock cycle @B24. Implementing a multiplier from LUTs is possible but consumes far more routing resources and achieves lower clock frequencies, making DSP blocks the preferred resource for convolution workloads.

A key technique for increasing throughput without adding DSP blocks is *multipumping*: running the DSP array in a dedicated clock domain at twice the main design frequency @BB21 @B24. Because DSP pipeline stages can be clocked faster than the surrounding combinational logic, this doubles the effective MAC throughput from a fixed DSP count. Multipumping requires a separate PLL-generated clock domain and synchronisation logic at the domain boundary — it is an architectural mode that changes the synthesised clock tree, not merely a runtime setting.

The two target platforms differ importantly in their fp32 support. The *Intel Arria 10 GX 1150* (1,518 DSP blocks, 20nm) provides variable-precision fixed-point DSP blocks but no hardened fp32 pipeline: while the $27 times 27$ precision mode can accommodate the 24-bit mantissa of a single-precision float, IEEE 754 arithmetic additionally requires exponent alignment, normalisation, and rounding that the fixed-point DSP core cannot perform natively, so fp32 MACs must be assembled from multiple chained DSP blocks together with LUT-based floating-point support logic @IntA10 @BB21. The *Intel Agilex 7* (Intel 7 process node) introduces *hardened fp32 in the DSP block itself*, so one DSP block handles one fp32 MAC natively @IntAgi7. Since this framework operates in fp32 throughout, the Agilex 7 is inherently more DSP-efficient for this workload — a difference expected to manifest in measurably lower DSP utilisation and power, and one of the cross-platform findings this thesis targets. Preliminary evidence for this advantage appears in the extended NADA evaluation on an eight-board Agilex 7 cluster, which reports more than $2 times$ lower energy per frame relative to comparable GPU clusters @KKS26.

DSP availability is the *primary binding constraint* on parallelism: the product $P_"in" times P_"out"$ (and any spatial unrolling) must not exceed the total DSP count @MCL17.

=== On-Chip Memory: M20K Blocks

High-throughput inference requires buffering weights, feature map tiles, and partial sums on-chip. Off-chip DRAM access latency would stall the DSP array regardless of parallelism. Both platforms use *M20K* blocks (20 Kbit of dual-port SRAM each, configurable in various aspect ratios) as the primary on-chip memory resource, collectively occupying approximately one-quarter of device area @BB21 @B24. Each device also provides *MLAB* (Memory Logic Array Block) — 640-bit distributed buffers co-located within LABs @BB21 @B24 — which suit small FIFOs and shift registers but are too shallow for the weight and activation buffers a CNN layer requires. M20K consumption scales with $P_"in"$, $P_"out"$, and tile size, making it the secondary binding constraint after DSPs. When channel counts grow large enough to exhaust on-chip memory, the design must tile the computation — processing subsets of channels sequentially — reducing effective parallelism.

=== Spatial Parallelism, Pipelining, and Resource Tradeoffs

FPGAs map computation directly to spatial hardware: many operations execute simultaneously in dedicated, fixed data paths. This suits CNN inference well because the computation graph is static (known at synthesis time), memory access patterns are regular, and the multiply-accumulate structure maps cleanly to a replicated DSP array @BB21. *Pipelining* complements parallelism — stages process different data items simultaneously, sustaining one result per clock cycle at full utilisation.

All three resource types (DSP, M20K, ALM/routing) are finite and interact. Doubling both $P_"in"$ and $P_"out"$ multiplies DSP usage fourfold; memory scales linearly with each; high utilisation increases routing congestion and may prevent meeting the target clock frequency @MCL17. Which resource is exhausted first depends on the specific combination of $P_"in"$, $P_"out"$, $P_"spatial"$, and layer configuration. Analytical prediction of the energy-optimal configuration is therefore difficult without empirical data — a central motivation for the design space exploration in this thesis.

== SpinalHDL

SpinalHDL is an open-source hardware description language embedded in Scala, a statically typed, multi-paradigm JVM language. Rather than being a standalone HDL, SpinalHDL is a library of Scala types and functions that describes hardware circuits; when the host Scala program is executed, an elaboration step traverses the circuit description and emits synthesisable VHDL or Verilog @SpH-doc @SpH-repo. The generated RTL is then processed by a standard vendor synthesis toolchain — in this framework, Intel Quartus Prime — without modification. SpinalHDL has been adopted as the implementation language for a family of FPGA-based network-attached accelerator frameworks at Fraunhofer HHI, where its generative programming model enables a hardware shell and supporting software libraries to be instantiated systematically for heterogeneous accelerator configurations @SS25.

=== Parametric Hardware Generation

The key advantage of embedding hardware description in a general-purpose language is that the full expressive power of Scala is available at elaboration time. Hardware modules can be parameterised by arbitrary Scala values — integers, enumerations, case classes, or compound data structures — and the emitted RTL changes structurally in response. This is qualitatively more powerful than VHDL generics or Verilog parameters, which are restricted to constant integer expressions resolvable at parse time. In SpinalHDL, conditionals, loops, recursive data structures, and higher-order functions can all govern what hardware is generated, without any of that complexity appearing in the output RTL @SpH-doc.

The convolutional layer used in this framework is parameterised by a case class whose fields include $P_"in"$, $P_"out"$, spatial parallelism, bit widths, and a multipumping enable flag @KKS24. Passing a different instance of this case class to the elaborator produces RTL for a different hardware configuration — a different number of DSP blocks, a different memory layout, a different clock tree — while the hardware description itself remains unchanged. The entire parameter sweep in Chapter 5 amounts to iterating over a structured collection of such instances and invoking the synthesis pipeline for each automatically.

=== Role in This Framework

NADA is implemented entirely in SpinalHDL @KKS24 @KKS26, and this framework inherits its convolutional layer RTL directly. The measurement harness — a `PowerMeasurementLayer` component that wraps a conv layer with a random input stimulus generator and an execution timer — is itself a SpinalHDL module, generated from the same parameterisation infrastructure. Automated hardware generation for each measurement configuration therefore requires no manual RTL authoring: configuration parameters are varied at the Scala level, elaboration and Quartus synthesis are invoked programmatically, and the resulting bitstreams are deployed and measured in sequence. This end-to-end automation from parameter to measurement is a prerequisite for the scale of the design space explored in Chapter 5. The underlying hardware infrastructure — providing the network-attached execution model and SpinalHDL shell into which the convolutional layer is integrated — is described in @SS25.

== Hardware Mapping <sec-hardware-mapping>

A convolutional layer is naturally expressed as a seven-deep nested loop: over batch index $N$, output channels $C_"out"$, input channels $C_"in"$, output spatial positions $(O_h, O_w)$, and kernel positions $(k_h, k_w)$. Each innermost iteration performs one MAC. Hardware cannot execute an unbounded loop nest — finite spatial resources must be allocated, and the computation must be scheduled across those resources over time. *Hardware mapping* is the problem of deciding which loop dimensions to *unroll* — allocating dedicated parallel hardware units — and which to *iterate* — time-multiplexing a single unit across multiple values in sequence @Li25. This single decision governs throughput, resource utilisation, memory access patterns, and, critically, energy consumption.

// [FIGURE: 7-nested loop nest of convolution, annotated with which dimensions are unrolled (P_in, P_out, P_spatial) vs. iterated, and where tile boundaries fall.]

=== Loop Tiling and Dataflow

When the full tensor dimensions exceed on-chip memory capacity, the loop nest is *tiled*: each dimension is split into an outer loop iterating over blocks and an inner loop iterating within a block. Outer tiles reside in off-chip DRAM; inner tiles are buffered in on-chip SRAM (M20K blocks in this framework) where access latency is low and energy per read is orders of magnitude lower than a DRAM access @CKES16 @MCL17. Tile sizes are chosen to fit within available on-chip memory, and the order in which tiles are processed determines how many times each loaded value is reused before eviction.

The pattern of data reuse across the three operand tensors — weights, input activations, and output partial sums — is called the *dataflow* of the accelerator. Three canonical strategies cover the primary design points @Li25 @CKES16. In *weight-stationary* (WS) dataflow, a set of kernel weights is loaded into registers once and held fixed while input activations stream past, maximising weight reuse and minimising weight memory bandwidth; this is the strategy employed by FINN's streaming inference pipeline @Umu17 and by the NADA framework studied in this thesis @KKS24. In *output-stationary* (OS) dataflow, partial output sums are kept fixed in accumulators while both inputs and weights stream through, minimising the number of partial-sum write-backs to memory. In *row-stationary* (RS) dataflow @CKES16, the computation is partitioned so that each processing element simultaneously reuses a full row of input activations and a full row of kernel weights, minimising total data movement across all three operands at the cost of a more complex interconnect structure.

Dataflow choice determines how frequently each on-chip memory port is accessed per @mac — which translates directly into switching activity in the routing fabric and therefore into dynamic power. This connection is formalised in @sec-power-energy. The NADA framework uses a weight-stationary variant @KKS24; characterising how the resulting memory access pattern interacts with the parallelism factors is a central concern of the energy analysis in Chapter 5.

=== Parallelism Dimensions <sec-parallelism-dims>

Within the tiled loop nest, three independent axes can be spatially unrolled, each corresponding to a dedicated parallelism factor @MCL17:

$P_"in"$ (_input channel parallelism_) unrolls the $C_"in"$ loop: $P_"in"$ MAC units compute different input channels simultaneously, each fed by a distinct slice of the weight and activation buffers.

$P_"out"$ (_output channel parallelism_) unrolls the $C_"out"$ loop: $P_"out"$ accumulators build up different output channels simultaneously, each summing contributions from all $P_"in"$ input channel units.

$P_"spatial"$ (_spatial parallelism_) unrolls one or both kernel spatial dimensions, enabling multiple kernel positions to be evaluated in the same cycle.

Together these determine instantaneous MAC throughput:

$
"throughput" prop P_"in" times P_"out" times P_"spatial"
$

and DSP consumption scales by the same product @MCL17. With $P_"spatial" = 1$ (no spatial unrolling, the common case for $3 times 3$ kernels in this framework), the dominant tradeoff is between $P_"in"$ and $P_"out"$. Both consume the same number of DSPs for a given product, but they differ in memory access pattern: $P_"out"$ replicates the input reads across more accumulators, while $P_"in"$ increases the number of weight values fetched per cycle. The energy implications of this asymmetry — holding $P_"in" times P_"out"$ constant while varying the ratio — are not captured by throughput-centric analysis @MCL17 and constitute a primary research question addressed in Chapter 5.

The specific $P_"in"$ and $P_"out"$ values for each layer are determined by the NADA planner's CP-SAT solver subject to device resource constraints @KKS24 @KKS26. The solver's objective is throughput; it has no energy term. Supplying the planner with empirical energy data indexed by $(P_"in", P_"out")$ — which this thesis provides — would enable energy-aware planning for the first time.

=== Memory Access Patterns and Energy

The relationship between parallelism and energy runs through memory access patterns and switching activity. Each clock cycle, $P_"in"$ input activations and $P_"in" times P_"out"$ weight values must be delivered to the MAC array from on-chip buffers. These reads drive data values through routing wires; the number of routing transitions per cycle scales with the parallelism factors. Since routing accounts for 50–70% of FPGA dynamic power @SKH02 @AN04, and since the $alpha dot C$ product in the dynamic power model scales with how much data moves through the fabric per cycle, parallelism increases power even when total MAC count is unchanged @AN04.

This decoupling of compute and memory power means that two configurations with identical total MAC counts but different $(P_"in", P_"out")$ decompositions can have meaningfully different power profiles. Analytical prediction of this difference from the loop structure alone is unreliable because the actual routing capacitance is layout-dependent — the same logical design can route differently depending on placement, and the resulting capacitance differences are significant @AN04. Empirical measurement is therefore necessary, which motivates the characterisation methodology in Chapter 5.

A trained model is represented in this framework as an @onnx graph @ONNX17, from which each layer's configuration — $C_"in"$, $C_"out"$, kernel size, stride, padding — is extracted. ONNX is a framework-agnostic format supported as an export target by all major training environments, decoupling the measurement framework from any particular training toolchain.

== Power and Energy <sec-power-energy>

*Power* ($P$, in watts) is the instantaneous rate of energy transfer; *energy* ($E$, in joules) is its integral over time:

$
E = integral P(t) dif t
$

For accelerator configurations that differ in parallelism factor — and therefore in execution time for a fixed workload — power alone is an incomplete comparison metric. A high-parallelism configuration may draw more power but finish faster; whether it is more energy-efficient depends on the product of both. Energy is the correct figure of merit when comparing configurations that perform the same computational task, because it captures the full cost of completing that task regardless of how long it takes @GZY19. As a practical example: a configuration drawing 5 W for 20 ms consumes 100 mJ, while one drawing 8 W for 10 ms consumes only 80 mJ — the higher-power configuration is more energy-efficient.

// [FIGURE: Power decomposition bar chart — device static / design static / design dynamic stacked, with baseline subtraction arrow showing the workload delta.]

=== Static Power

Static power arises from leakage current through transistor junctions regardless of switching activity. Intel FPGAs decompose static power into two distinct components @Int12. *Device static* is the baseline leakage of the unprogrammed silicon — a function of die area, process node, and junction temperature — and is constant for a given device at a given temperature. *Design static* is the additional leakage attributable to the programmed fabric: every SRAM configuration cell, every routing multiplexer transistor, and every instantiated hard block (DSP, M20K, I/O) contributes a small but non-zero leakage current. Design static therefore scales with the size and resource utilisation of the loaded bitstream — a configuration with a larger $P_"in" times P_"out"$ product instantiates more DSP blocks, programs more routing multiplexers, and uses more M20K blocks, raising design static power even when no data is flowing through the design.

Static power is temperature-dependent: leakage current increases with junction temperature as subthreshold conduction rises, so the static baseline of a running device drifts upward as it heats from its initial state to thermal equilibrium @Int12. This thermal drift must be accounted for in any power measurement methodology; the approach taken in Chapter 5 is discussed in @sec-measurement.

=== Dynamic Power

Dynamic power is dissipated when logic nodes switch state, charging and discharging associated capacitances. The standard CMOS model is @AN04:

$
P_"dynamic" = alpha dot C dot V^2 dot f
$

where $alpha$ is the switching activity factor (the fraction of nodes that switch each clock cycle, $0 <= alpha <= 1$), $C$ is the total switched capacitance, $V$ is the supply voltage, and $f$ is the clock frequency. Voltage is fixed by the process node; frequency is a design parameter; $alpha$ and $C$ are determined by the circuit and how it is driven.

In FPGAs, the dominant contributor to switched capacitance is the programmable routing fabric, not the logic cells themselves. Empirical measurements on commercial FPGAs consistently find that 50–70% of total dynamic power is dissipated in the interconnect network @SKH02. This result is explained analytically by the composition of FPGA routing: wire segments are longer than in equivalent ASICs — because programmable routing requires additional silicon area for SRAM configuration cells and pass-transistor switches — and a large fraction of those switch capacitances are driven on every transition @AN04. As discussed in @sec-fpga-alm, programmable routing accounts for over 50% of total fabric area @BB21, which directly implies it carries the majority of switched capacitance. Intel-specific power modelling confirms routing as the dominant dynamic power component in Stratix- and Arria-family devices @Int12.

The implication for CNN accelerator design is that reducing data movement through the routing fabric — through improved dataflow, tiling, or reduced fanout — can lower dynamic power even while maintaining the same MAC throughput @AN04 @CKES16 @GZY19.

=== Switching Activity and Data Movement

The switching activity factor $alpha$ is not determined by the computation alone: it depends on how data moves through the fabric. Each clock cycle, the MAC array must be fed from on-chip buffers via routing wires. As established in @sec-parallelism-dims, the number of data transfers per cycle scales with $P_"in"$ and $P_"out"$: larger parallelism factors drive more values through more routing paths per cycle, increasing $alpha$ and therefore $P_"dynamic"$. This occurs even when total MAC count is held constant — two configurations performing the same total number of MACs over the same workload can have different power profiles if their memory access patterns differ.

This decoupling of compute and communication power is the fundamental reason that parallelism strategy affects energy independently of throughput, and it is the primary motivation for the empirical characterisation in Chapter 5. Analytical models that predict power from MAC count or resource utilisation alone cannot capture this effect, because $alpha dot C$ is layout-dependent and cannot be reliably predicted from the RTL description before synthesis and place-and-route @AN04.

=== Measurement and Baseline Subtraction <sec-measurement>

Board-level power measurement — monitoring voltage and current on the FPGA's core supply rails — captures total device power: device static, design static, and design dynamic combined. It is the natural measurement approach for this framework because it accounts for all power components without assumptions about which are active; on-chip voltage sensors provide higher temporal resolution but measure only a subset of rails and may miss significant contributors @Int12.

Since total board power includes a large static offset, the workload's dynamic contribution must be isolated by *baseline subtraction*: measuring idle power with the target bitstream loaded and all clocks running, then subtracting from the active-computation measurement:

$
Delta P = P_"active" - P_"idle"
$

This $Delta P$ isolates the switching activity introduced by the computation from both device static and design static @Int12. Because design static scales with the programmed design — not with data activity — it is present in both measurements and cancels in the subtraction, leaving only the dynamic workload component.

Crucially, because design static varies between configurations (larger designs have higher design static @Int12), the baseline must be measured for each configuration individually using the same bitstream. A single universal idle floor cannot be subtracted across different parallelism settings without introducing a systematic error proportional to the design size difference.

Temperature introduces a further subtlety: because leakage is temperature-dependent, a baseline measured before thermal equilibrium is reached will underestimate the true idle power at operating temperature, inflating the apparent $Delta P$. This is addressed in the measurement methodology by allowing both idle and active phases to reach thermal equilibrium within the same continuous test run before sampling, so that both measurements reflect the same junction temperature. The resulting workload energy for a single forward pass is then:

$
E_"workload" = Delta P times t_"execution"
$

where $t_"execution"$ is measured concurrently. The full measurement protocol, instrumentation setup, and validation procedure are described in Chapter 5.

