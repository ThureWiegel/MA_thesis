== Convolutional Neural Networks

@cnn are a class of deep neural networks whose architecture is shaped by two structural inductive biases: _local connectivity_, meaning each neuron connects only to a spatially local region of its input, and _weight sharing_, meaning the same learnable kernel is applied at every spatial position. Together these properties dramatically reduce the number of free parameters relative to a fully connected layer of equivalent spatial extent, and confer approximate translation invariance to the learned representations @GBC16. Since the publication of LeNet @LBBH98 and the subsequent breakthrough on large-scale image recognition with AlexNet @KSH12, @cnn:pl have become the standard backbone for computer vision and are widely deployed in applications ranging from medical imaging to autonomous driving @LBH15.

From a hardware perspective, the computational structure of CNNs is unusually regular: the same multiply-accumulate (MAC) pattern repeats across all spatial positions and channels, the computation graph is fixed at inference time, and memory access follows predictable strides. This regularity makes CNNs natural candidates for spatial parallelism on dedicated accelerators such as FPGAs @B+24, and motivates the hardware-centric analysis throughout this thesis.

// [FIGURE: Schematic of a CNN pipeline — input image → conv layers → feature maps → output, showing the progression of feature map depth and spatial reduction through the network.]

=== The Convolution Operation

The central computational primitive in a CNN is the discrete convolution. A convolutional layer takes an input volume with $C_"in"$ channels and applies $C_"out"$ independent sets of learnable kernels of spatial size $k_h times k_w$. The output feature map for channel $c_"out"$ at position $(i, j)$ is:

$
y_(c_"out")[i, j] = sum_(c=0)^(C_"in" - 1) sum_(m=0)^(k_h - 1) sum_(n=0)^(k_w - 1) x_c [i dot S + m, j dot S + n] dot w_(c_"out", c) [m, n]
$

where $S$ is the stride. Applying all $C_"out"$ kernel sets produces an output volume of shape $H_"out" times W_"out" times C_"out"$, where each output channel represents the spatial activation map of one learned filter @LBBH98 @GBC16.

=== Kernel, Stride, Padding, and Output Dimensions

Three hyperparameters govern the spatial relationship between input and output feature maps: the kernel size $(k_h, k_w)$, stride $S$, and padding $P$. Smaller kernels ($3 times 3$) dominate modern architectures because stacking them achieves larger effective receptive fields at lower parameter cost than a single large kernel @HZRS16. Padding adds zeros around the input border to control output size independently of kernel size; alternative strategies such as tiling replicate border values instead. For a square kernel $k_h = k_w = k$ and symmetric padding, the output spatial dimensions are:

$
H_"out" = floor((H_"in" - k + 2P) \/ S) + 1, quad W_"out" = floor((W_"in" - k + 2P) \/ S) + 1
$

With same-padding ($P = (k-1)/2$, $S = 1$), the spatial resolution is preserved ($H_"out" = H_"in"$), which is common in modern architectures.

=== Feature Maps and Channel Depth

The output of a convolutional layer — the feature map volume — contains $C_"out"$ channels, each capturing the activation of one learned filter across all spatial positions. As feature maps pass through successive layers, their spatial resolution typically decreases while channel depth increases. Early layers learn low-level features such as edges and colour gradients; deeper layers detect progressively more abstract, semantically meaningful patterns @GBC16. This hierarchical decomposition is a key structural property of CNNs. Channel depth can also be reduced deliberately: a $1 times 1$ _pointwise convolution_ applies a learned linear combination across channels without any spatial extent, and is widely used in efficient architectures such as MobileNet @HZRS16b to control the channel dimension independently of spatial processing.

// [FIGURE: Feature map evolution — shrinking H×W, growing C_out — across network depth.]

=== Forward Pass and Multiply-Accumulate Operations

During inference, the dominant computation is the multiply-accumulate (MAC) operation: one activation is multiplied by one weight and accumulated into a running sum. Summed over all spatial positions, input channels, and output channels, the total MAC count for a single convolutional layer is:

$
"MACs"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

MAC operations account for the overwhelming majority of computation in CNN inference — in VGG-19, convolutional layers represent over 90% of total operations @SZ15. This dominance motivates using MAC count as the standard hardware-agnostic compute proxy @GBC16, and forms the basis for the $"MacOps"$ metric developed in Chapter 5. In software implementations, convolution is commonly recast as a matrix multiplication via the im2col transformation, which reshapes each receptive field into a column vector so that all output channels can be computed with a single generalised matrix multiply (GEMM) @CPS06; while efficient on CPUs and GPUs, this transformation duplicates input data and is not applied in the hardware accelerator studied here.

=== Backward Pass and Training

Training requires computing gradients of a loss function with respect to all weights via backpropagation @RHW86. This involves storing intermediate activations from the forward pass and computing gradient convolutions; the combined forward and backward passes require approximately three times the compute and memory of inference alone @GBC16 @KKS24. The framework therefore operates in *inference-only* mode, which disables the backward pass, reducing memory footprint and reflecting the typical CNN accelerator deployment scenario.

=== Numerical Precision

Deployed accelerators commonly use fixed-point formats (INT8, INT4) for higher throughput and lower power, as floating-point arithmetic incurs substantially greater energy and area cost per MAC operation than integer equivalents @LGW+21. This framework uses 32-bit floating-point (fp32) throughout for two reasons: it directly mirrors the current NADA implementation @KKS24, and it eliminates quantization as a confounding variable so that observed energy differences between configurations reflect architectural and parallelism effects only. An alternative mixed-precision scheme — fp32 weights with fixed-point activations — has been shown to reduce weight-storage memory by 36% and power consumption by approximately 50% relative to full fp32 @Lai17, and warrants consideration in future work. The resource implications of the fp32 choice on the two target FPGA platforms are discussed in @sec-fpga-dsp.
