== Convolutional Neural Networks

Convolutional Neural Networks (CNNs) are a class of deep neural networks designed to process grid-structured data, most commonly images. Their defining feature is the use of learned convolutional filters to extract spatial features hierarchically across the depth of the network. Since their emergence as a dominant approach to image recognition @KSH12, CNNs have become the standard building block for a broad range of computer vision tasks.

// [FIGURE: Schematic of a CNN pipeline — input image → conv layers → feature maps → output, showing the progression of feature map depth and spatial reduction through the network.]

=== The Convolution Operation

The central computational primitive in a CNN is the discrete convolution. A convolutional layer takes an input volume with $C_"in"$ channels and applies $C_"out"$ independent sets of learnable kernels of spatial size $k_h times k_w$. The output feature map for channel $c_"out"$ at position $(i, j)$ is:

$
y_(c_"out")[i, j] = sum_(c=0)^(C_"in" - 1) sum_(m=0)^(k_h - 1) sum_(n=0)^(k_w - 1) x_c [i dot S + m, j dot S + n] dot w_(c_"out", c) [m, n]
$

where $S$ is the stride. Applying all $C_"out"$ kernel sets produces an output volume of shape $H_"out" times W_"out" times C_"out"$, where each output channel represents the spatial activation map of one learned filter.

// [CITATION: @LBBH98 for the canonical convolutional network formulation; @GBC16 Ch. 9 for formal mathematical treatment.]

=== Kernel, Stride, Padding, and Output Dimensions

Three hyperparameters govern the spatial relationship between input and output feature maps: the kernel size $(k_h, k_w)$, stride $S$, and padding $P$. Smaller kernels ($3 times 3$) dominate modern architectures because stacking them achieves larger effective receptive fields at lower parameter cost than a single large kernel @HZRS16. Padding adds zeros around the input border to control output size independently of kernel size. For a square kernel $k_h = k_w = k$ and symmetric padding, the output spatial dimensions are:

$
H_"out" = ⌊(H_"in" - k + 2P) / S⌋ + 1, quad W_"out" = ⌊(W_"in" - k + 2P) / S⌋ + 1
$

With same-padding ($P = (k-1)/2$, $S = 1$), the spatial resolution is preserved ($H_"out" = H_"in"$), which is common in modern architectures.

=== Feature Maps and Channel Depth

The output of a convolutional layer — the feature map volume — contains $C_"out"$ channels, each capturing the activation of one learned filter across all spatial positions. As feature maps pass through successive layers, their spatial resolution typically decreases while channel depth increases. Early layers learn low-level features such as edges and colour gradients; deeper layers detect progressively more abstract, semantically meaningful patterns @GBC16. This hierarchical decomposition is a key structural property of CNNs.

// [FIGURE: Feature map evolution — shrinking H×W, growing C_out — across network depth.]

=== Forward Pass and Multiply-Accumulate Operations

During inference, the dominant computation is the multiply-accumulate (MAC) operation: one activation is multiplied by one weight and accumulated into a running sum. Summed over all spatial positions, input channels, and output channels, the total MAC count for a single convolutional layer is:

$
"MACs"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

MAC operations account for the overwhelming majority of computation in CNN inference — in VGG-19, convolutional layers represent over 90% of total operations @SZ15. This dominance motivates using MAC count as the standard hardware-agnostic compute proxy @GBC16, and forms the basis for the $"MacOps"$ metric developed in Chapter 5.

=== Backward Pass and Training

Training requires computing gradients of a loss function with respect to all weights via backpropagation @RHW86. This involves storing intermediate activations from the forward pass and computing gradient convolutions, roughly doubling both memory requirements and compute relative to inference. The framework therefore operates in *inference-only* mode, which disables the backward pass, reducing memory footprint and reflecting the typical CNN accelerator deployment scenario.

// [CITATION: @RHW86 for backpropagation; @GBC16 for full treatment.]

=== Numerical Precision

Deployed accelerators commonly use fixed-point formats (INT8, INT4) for higher throughput and lower power @LGW21. This framework uses 32-bit floating-point (fp32) throughout. fp32 directly mirrors the current NADA implementation and eliminates quantization as a confounding variable: observed energy differences between configurations reflect architectural and parallelism effects only, not precision effects. The resource implications of this choice on the two target FPGA platforms are discussed in @sec-fpga-dsp.

// [CITATION: @LGW21 for quantization tradeoffs.]
