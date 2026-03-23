= Theoretical Background

== Convolutional Neural Networks

@cnn are a class of deep neural networks designed for data with spatial or local structure, most commonly two-dimensional images. Their architecture is built around two core design principles: *local connectivity*, where each neuron processes only a limited spatial neighborhood, and *weight sharing*, where the same learned kernel is applied across spatial positions. Relative to fully connected layers over the same spatial extent, these principles greatly reduce parameter count while preserving sensitivity to local spatial structure @GBC16. Since the introduction of LeNet @LBBH98 and the large-scale image-recognition breakthrough achieved by AlexNet @KSH12, @cnn:pl have become the dominant backbone of modern computer vision and are now used in applications ranging from medical imaging to autonomous driving @LBH15.

In this thesis, two operational phases of @cnn:pl are distinguished. During *training*, model parameters (weights) are adjusted iteratively to minimise a loss function computed over labelled examples. During *inference*, a model with fixed, already-trained weights is applied to new inputs to produce predictions. The two phases impose very different computational and memory demands, as discussed in the subsections below.

From a hardware perspective, @cnn workloads are particularly attractive because their computation is highly regular. The same @mac pattern is repeated across spatial positions and channels, the layer structure is fixed during inference, and memory accesses follow predictable strides determined by the layer geometry. This regularity makes @cnn:pl well suited to parallelism on dedicated *hardware accelerators* which are designed to execute convolution operations efficiently, in contrast to general-purpose processors. @fpga:pl are one such accelerator class, as they can be configured to implement a parallel @mac array tailored to a given layer's dimensions @B24 @NVSM17. This hardware-centric view motivates the treatment adopted throughout this thesis. A structural overview of a full @cnn pipeline is provided in @fig-cnn-overview.

#figure(
	[CNN pipeline figure placeholder. Replace with final schematic image.],
	caption: [Structural overview of a canonical CNN pipeline from input image to output representation, illustrating decreasing spatial resolution and increasing feature depth across layers.]
) <fig-cnn-overview>

=== The Convolution Operation

The central computational primitive in a CNN is the discrete convolution, or more precisely the cross-correlation operation used in most deep-learning implementations @GBC16. A convolutional layer takes an input volume with $C_"in"$ channels and applies $C_"out"$ independent sets of learnable kernels of spatial size $k_h times k_w$. For zero-padded input $x^"pad"$, the output feature map for channel $c_"out"$ at spatial position $(i, j)$ is:

$
y_(c_"out")[i, j] = sum_(c=0)^(C_"in" - 1) sum_(m=0)^(k_h - 1) sum_(n=0)^(k_w - 1) x^"pad"_c[i dot S + m, j dot S + n] dot w_(c_"out", c)[m, n]
$

where $S$ is the stride. Applying all $C_"out"$ kernel sets produces an output volume of shape $H_"out" times W_"out" times C_"out"$, in which each output channel represents the spatial activation map of one learned filter @LBBH98 @GBC16.

=== Kernel, Stride, Padding, and Output Dimensions <sec-conv-dims>

Three hyperparameters govern the spatial relationship between input and output feature maps: the kernel size $(k_h, k_w)$, stride $S$, and padding $P$. Smaller kernels such as $3 times 3$ dominate many modern architectures because stacking several small kernels yields a larger effective receptive field (the region of the input that influences a single output activation) at lower parameter cost than a single large kernel @HZRS16. Stride is the step size between successive kernel applications: a stride of $S = 1$ places the kernel at every input position, while $S = 2$ advances two positions at a time, halving the output resolution and serving as the primary spatial downsampling mechanism in @cnn architectures. Padding adds values around the input boundary, most commonly zeros, to control output size independently of kernel size; alternative schemes such as replicate or reflection padding are also used in some settings. For a square kernel $k_h = k_w = k$ and symmetric padding, the output spatial dimensions are:

$
H_"out" = floor((H_"in" - k + 2P) / S) + 1, quad W_"out" = floor((W_"in" - k + 2P) / S) + 1
$

With same-padding ($P = (k - 1)/2$, $S = 1$ for odd $k$), the spatial resolution is preserved so that $H_"out" = H_"in"$ and $W_"out" = W_"in"$. Preserving spatial resolution in this way is a common pattern in modern @cnn architectures, particularly in intermediate layers where feature map size is maintained across multiple stages @HZRS16.

=== Feature Maps and Channel Depth

The output of a convolutional layer, often referred to as a feature-map volume, contains $C_"out"$ channels, each capturing the response of one learned filter across all spatial positions. As data passes through successive layers, spatial resolution typically decreases through strided convolutions while channel depth increases, reflecting the tradeoff between spatial and semantic detail that characterises deep @cnn architectures @GBC16. This pattern of shrinking $H times W$ and growing $C$ directly determines the layer geometries sampled in this study.

=== Forward Pass and Multiply-Accumulate Operations

The *forward pass* is the sequential computation through the network from input to output: input data enters the first layer, each layer transforms its input volume into an output volume using its learned weights, and the final layer produces a prediction. During this pass, the dominant arithmetic operation is the @mac operation: one activation is multiplied by one weight and added to a running partial sum. Summed over all spatial positions, input channels, and output channels, the total @mac count for a single convolutional layer is:

$
"MACs"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

A full @cnn pipeline also includes other layer types such as pooling, activation functions, batch normalisation, and fully connected layers, but convolutional layers dominate the arithmetic workload: in VGG-19, for example, they account for more than 90% of total operations @SZ15. This thesis therefore focuses exclusively on convolutional layers. The dominance of @mac operations motivates their use as a hardware-agnostic proxy for computational cost @GBC16 and underlies the $"MacOps"$ metric used later in this thesis.

=== Backward Pass and Training

Training a @cnn requires a *backward pass* following each forward pass. This backward pass is computed via backpropagation @RHW86: intermediate activations from the forward pass are retained in memory so that gradients of the loss with respect to both weights and activations can be computed in reverse order through the network, and the weights are subsequently updated. This imposes substantially greater compute and memory demands than inference alone @GBC16 @KKS26. The convolutional layer implementation studied in this thesis supports both full training and inference-only operation. The main measurement campaigns in this thesis run in *full training mode*, processing both a forward and a backward pass per frame, to stress the hardware uniformly and obtain an energy characterisation that is not limited to inference-only deployment. Inference-only operation is used selectively for high-resource configurations where the reduced compute pressure of a single pass is needed to fit within device constraints.

=== Numerical Precision

Hardware implementations of @cnn inference commonly use reduced-precision formats such as INT8 or INT4 because fixed-point arithmetic offers higher throughput and lower energy per @mac operation than floating-point at the same silicon area @LGW21. This framework uses 32-bit floating-point (fp32) throughout. The primary reason is that the framework is built upon the @nada SpinalHDL accelerator framework @KKS24 (discussed in @sec-nada), which operates natively in fp32; precision is therefore an inherited property of the underlying implementation rather than an independent design choice in this study. A secondary benefit is that fp32 eliminates quantisation as a confounding variable, so that measured energy differences between configurations can be attributed to architectural and parallelism effects alone.

Mixed-precision alternatives remain highly relevant. For example, using fp32 weights together with fixed-point activations has been shown to reduce both storage requirements and power consumption substantially relative to a full-fp32 implementation @Lai17. Such approaches are therefore an important direction for future work, but they are intentionally excluded from the present study to preserve comparability across all tested configurations. The resource implications of the fp32 design choice on the two target @fpga platforms are discussed in @sec-fpga-dsp.



== FPGA Architecture

@fpga are reconfigurable integrated circuits whose logic function is defined after manufacturing by programming them with a configuration bitstream. Unlike @asic:pl (fixed at fabrication) or @cpu:pl (executing a fixed instruction set), an @fpga can be configured to implement any digital circuit within its resource budget, and reconfigured as requirements change @BB21. This flexibility carries an overhead: circuits realised from programmable logic alone are approximately $35 times$ larger and $4 times$ slower than equivalent @asic implementations @BB21. Modern @fpga:pl partially compensate by embedding dedicated *hard blocks* (@dsp multiplier-accumulators and block @sram) which deliver near-@asic efficiency for the specific operations they target. The combination of these hard blocks with the ability to instantiate many parallel compute units across the device fabric makes @fpga:pl a compelling platform for @cnn acceleration @B24, competitive with @gpu:pl on energy efficiency even at floating-point precision @NVSM17. A structural overview of the @fpga resource hierarchy is provided in @fig-fpga-hierarchy.

#figure(
	[FPGA hierarchy figure placeholder. Replace with the final hierarchy diagram.],
	caption: [FPGA resource hierarchy from LUT/ALM/LAB fabric to device-level organization, with DSP and M20K hard blocks highlighted.]
) <fig-fpga-hierarchy>

=== Programmable Logic: ALMs and Routing <sec-fpga-alm>

The Intel @fpga:pl this thesis is based on organise programmable logic into *@alm:pl*. Each @alm contains an SRAM-based, 8-input fracturable @lut (capable of implementing any 6-input boolean function, or two independent smaller functions simultaneously), paired with carry-chain adders and registers @BB21. Ten @alm:pl form a *@lab* that shares local routing and clock signals. @lab:pl tile the device alongside dedicated hard blocks, all connected by a programmable routing fabric; in typical @fpga designs this interconnect accounts for over 50% of both total fabric area and critical path delay @BB21, making routing the dominant bottleneck on achievable clock frequency and the primary concern at high resource utilisation.

=== DSP Blocks: MAC Units and Multipumping <sec-fpga-dsp>

FPGAs provide dedicated *@dsp blocks* (pre-fabricated multiplier-accumulator units) for efficient @mac execution. Intel's variable-precision @dsp blocks support configurable precision modes; in the standard dual $18 times 19$ mode used for @cnn inference, one @dsp block delivers two @mac operations per clock cycle @B24. Implementing a multiplier from @lut:pl is possible but consumes far more routing resources and achieves lower clock frequencies, making @dsp blocks the preferred resource for convolution workloads.

A key technique for increasing throughput without adding @dsp blocks is *multipumping*: running the @dsp array in a dedicated clock domain at twice the main design frequency @BB21 @B24. Because @dsp pipeline stages can be clocked faster than the surrounding combinational logic, this doubles the effective @mac throughput from a fixed @dsp count. Multipumping requires a separate @pll\-generated clock domain and synchronisation logic at the domain boundary.

For this thesis, the key point is that fp32 support is more resource-intensive than fixed-point execution on @fpga:pl. Even when variable-precision @dsp modes are available, implementing IEEE 754 operations requires additional datapath logic for exponent alignment, normalisation, and rounding, which increases area and routing pressure relative to integer or fixed-point implementations @BB21 @B24. Because the measurement framework operates in fp32 throughout, this extra cost is treated as a fixed design condition rather than an independent variable.

@dsp availability is the *primary binding constraint* on parallelism: the product $P_"in" times P_"out"$ (and any spatial unrolling) must not exceed the total @dsp count @MCL17.

=== On-Chip Memory

High-throughput inference requires buffering weights, feature map tiles, and partial sums on-chip. Off-chip @dram access latency would stall the @dsp array regardless of parallelism. Both used platforms use *M20K* blocks (20 Kbit of dual-port @sram each, configurable in various aspect ratios) as the primary on-chip memory resource, collectively occupying approximately one-quarter of device area @BB21 @B24. Each device also provides *@mlab*, comprising 640-bit distributed buffers co-located within @lab:pl @BB21 @B24, which suit small FIFOs and shift registers but are too shallow for the weight and activation buffers a @cnn layer requires. M20K consumption scales with $P_"in"$, $P_"out"$, and tile size, making it the secondary binding constraint after @dsp:pl.

=== Parallelism, Pipelining, and Resource Tradeoffs

@fpga:pl execute computation by distributing it across dedicated physical hardware: many operations run simultaneously in fixed data paths rather than executing one at a time on a shared processor. This suits @cnn inference well because the computation graph is static (known at synthesis time), memory access patterns are regular, and the multiply-accumulate structure maps cleanly to a replicated @dsp array @BB21. *Pipelining* complements parallelism: stages process different data items simultaneously, sustaining one result per clock cycle at full utilisation.

All three resource types (@dsp, M20K, @alm/routing) are finite and interact. Doubling both $P_"in"$ and $P_"out"$ multiplies @dsp usage fourfold; memory scales linearly with each; high utilisation increases routing congestion and may prevent meeting the target clock frequency @MCL17. Which resource is exhausted first depends on the specific combination of $P_"in"$, $P_"out"$, $P_"spatial"$ (defined in @sec-parallelism-dims), and layer configuration. Analytical prediction of the energy-optimal configuration is therefore difficult without empirical data, which is the central motivation for the design space exploration in this thesis. Efficiently generating and synthesising the large number of distinct hardware variants that such an exploration requires calls for a programmatic approach to hardware description, introduced in the following section.



== SpinalHDL

SpinalHDL is an open-source hardware description language embedded in Scala, a statically typed, multi-paradigm JVM language. Rather than being a standalone HDL, SpinalHDL is a library of Scala types and functions that describes hardware circuits; when the host Scala program is executed, an elaboration step traverses the circuit description and emits synthesisable @vhdl or Verilog @SpH-doc @SpH-repo. The generated @rtl is then processed by a standard vendor synthesis toolchain (in this framework, Intel Quartus Prime) without modification.

=== Parametric Hardware Generation

The key advantage of embedding hardware description in a general-purpose language is that the full expressive power of Scala is available at elaboration time. Hardware modules can be parameterised by arbitrary Scala values (integers, enumerations, case classes, or compound data structures) and the emitted @rtl changes structurally in response. This is qualitatively more powerful than @vhdl generics or Verilog parameters, which are restricted to constant integer expressions resolvable at parse time. In SpinalHDL, conditionals, loops, recursive data structures, and higher-order functions can all govern what hardware is generated, without any of that complexity appearing in the output @rtl @SpH-doc. A further practical benefit is that parameter errors surface immediately as Scala type errors at elaboration time, rather than only after a full synthesis run, which is significant when generating a large number of hardware variants.

The convolutional layer used in this framework is parameterised by a case class whose fields include $P_"in"$, $P_"out"$, spatial parallelism, bit widths, and a multipumping enable flag @KKS24. Passing a different instance of this case class to the elaborator produces @rtl for a different hardware configuration, with a different number of @dsp blocks, memory layout, and clock tree, while the hardware description itself remains unchanged. The entire parameter sweep in Chapter 5 amounts to iterating over a structured collection of such instances and invoking the synthesis pipeline for each automatically.

=== Role in This Framework

@nada is implemented entirely in SpinalHDL @KKS24 @KKS26, and this framework reuses that infrastructure directly. In this thesis context, SpinalHDL serves as the generation layer that maps convolution-layer parameter sets to concrete hardware variants without requiring manual @rtl rewriting for each configuration. Control, memory access, and accelerator integration are handled by reusable infrastructure components, while synthesis is performed through the standard Quartus flow. This enables systematic design-space exploration in which many configurations can be generated, synthesized, and evaluated under consistent conditions. With this implementation substrate established, the following section addresses how the convolutional computation is scheduled onto that hardware.

== Hardeware Mapping
- mapping convolution to hardware
- parallelism factors
- memory usage in @fpga:pl

== Power and Energy in @fpga:pl
- Power vs energy
- power components: static, dynamic, leakage
- power consumption modeling in @fpga:pl