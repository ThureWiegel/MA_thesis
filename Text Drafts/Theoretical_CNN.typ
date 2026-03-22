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

=== Kernel, Stride, Padding, and Output Dimensions <sec-conv-dims>

Three hyperparameters govern the spatial relationship between input and output feature maps: the kernel size $(k_h, k_w)$, stride $S$, and padding $P$. Smaller kernels such as $3 times 3$ dominate many modern architectures because stacking several small kernels yields a larger effective receptive field at lower parameter cost than a single large kernel @HZRS16. Padding adds values around the input boundary, most commonly zeros, to control output size independently of kernel size; alternative schemes such as replicate or reflection padding are also used in some settings. For a square kernel $k_h = k_w = k$ and symmetric padding, the output spatial dimensions are:

$
H_"out" = floor((H_"in" - k + 2P) / S) + 1, quad W_"out" = floor((W_"in" - k + 2P) / S) + 1
$

With same-padding ($P = (k - 1)/2$, $S = 1$ for odd $k$), the spatial resolution is preserved so that $H_"out" = H_"in"$ and $W_"out" = W_"in"$. Preserving spatial resolution in this way is a common pattern in modern CNN architectures, particularly in intermediate layers where feature map size is maintained across multiple stages @HZRS16.

=== Feature Maps and Channel Depth

The output of a convolutional layer, often referred to as a feature-map volume, contains $C_"out"$ channels, each capturing the response of one learned filter across all spatial positions. As data passes through successive layers, spatial resolution often decreases while channel depth increases. Early layers typically respond to low-level structures such as edges, corners, and colour gradients, whereas deeper layers capture increasingly abstract and semantically meaningful patterns @GBC16. This progression from local low-level features to high-level representations is one of the defining characteristics of @cnn:pl.

// [FIGURE: Feature map evolution — shrinking H×W, growing C_out — across network depth.]

=== Forward Pass and Multiply-Accumulate Operations

During inference, the dominant arithmetic operation is the multiply-accumulate: one activation is multiplied by one weight and added to a running partial sum. Summed over all spatial positions, input channels, and output channels, the total MAC count for a single convolutional layer is:

$
"MACs"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

MAC operations account for the overwhelming majority of arithmetic work in CNN inference. For example, in VGG-19, convolutional layers account for more than 90% of the total operations @SZ15. This dominance motivates the use of MAC count as a hardware-agnostic proxy for computational cost @GBC16 and underlies the $"MacOps"$ metric used later in this thesis.

=== Backward Pass and Training

Training a CNN requires backpropagation @RHW86, in which intermediate activations from the forward pass are retained in memory so that gradients of the loss with respect to both weights and activations can be computed in reverse order through the network. This imposes substantially greater compute and memory demands than inference alone @GBC16 @KKS26. The convolutional layer implementation studied in this thesis supports both full training and inference-only operation. The main measurement campaigns in this thesis run in *full training mode* — processing both a forward and a backward pass per frame — to stress the hardware uniformly and obtain an energy characterisation that is not limited to inference-only deployment. Inference-only operation is used selectively for high-resource configurations where the reduced compute pressure of a single pass is needed to fit within device constraints.

=== Numerical Precision

Hardware implementations of CNN inference commonly use reduced-precision formats such as INT8 or INT4 because fixed-point arithmetic offers higher throughput and lower energy per MAC operation than floating-point at the same silicon area @LGW21. This framework uses 32-bit floating-point (fp32) throughout. The primary reason is that the framework is built upon the NADA SpinalHDL accelerator framework @KKS24 (introduced in @sec-spinalhdl), which operates natively in fp32; precision is therefore an inherited property of the underlying implementation rather than an independent design choice in this study. A secondary benefit is that fp32 eliminates quantisation as a confounding variable, so that measured energy differences between configurations can be attributed to architectural and parallelism effects alone.

Mixed-precision alternatives remain highly relevant. For example, using fp32 weights together with fixed-point activations has been shown to reduce both storage requirements and power consumption substantially relative to a full-fp32 implementation @Lai17. Such approaches are therefore an important direction for future work, but they are intentionally excluded from the present study to preserve comparability across all tested configurations. The resource implications of the fp32 design choice on the two target @fpga platforms are discussed in @sec-fpga-dsp.
