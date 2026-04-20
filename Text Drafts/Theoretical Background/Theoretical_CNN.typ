== Convolutional Neural Networks <sec-cnn>

@cnn are a class of deep neural networks designed for data with spatial or local structure, most commonly two-dimensional images. Their architecture is built around two core design principles: *local connectivity*, where each neuron processes only a limited spatial neighborhood, and *weight sharing*, where the same learned kernel is applied across spatial positions. Relative to fully connected layers over the same spatial extent, these principles greatly reduce parameter count while preserving sensitivity to local spatial structure @GBC16. Since the introduction of LeNet @LBBH98 and the large-scale image-recognition breakthrough achieved by AlexNet @KSH12 in 2012, @cnn:pl have become the dominant backbone of modern computer vision and are now used in applications ranging from medical imaging to autonomous driving @LBH15.

In this thesis, two operational phases of @cnn:pl are distinguished. During *training*, model parameters (weights) are adjusted iteratively to minimise a loss function computed over labelled examples. During *inference*, a model with fixed, already-trained weights is applied to new inputs to produce predictions. The two phases impose very different computational and memory demands, as discussed in the subsections below.

From a hardware perspective, @cnn workloads are particularly attractive because their computation is highly regular. The same @mac pattern is repeated across spatial positions and channels, the layer structure is fixed during inference, and memory accesses follow predictable patterns determined by the layer geometry. This regularity makes @cnn:pl well suited to parallelism on dedicated *hardware accelerators* which are designed to execute convolution operations efficiently, in contrast to general-purpose processors. @fpga:pl are one such accelerator class, as they can be configured to implement a parallel @mac array tailored to a given layer's dimensions @B24 @NVSM17. This hardware-centric view motivates the treatment adopted throughout this thesis. A structural overview of a full @cnn pipeline is provided in @fig-cnn-overview.

#figure(
	[CNN pipeline figure placeholder.],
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

=== Forward and Backward Passes, and Multiply-Accumulate Operations

The *forward pass* is the sequential computation through the network from input to output: input data enters the first layer, each layer transforms its input volume into an output volume using its learned weights, and the final layer produces a prediction. During this pass, the dominant arithmetic operation is the @mac operation: one activation is multiplied by one weight and added to a running partial sum. Summed over all spatial positions, input channels, and output channels, the total @mac count for a single convolutional layer is:

$
"MAC"_"layer" = C_"in" dot C_"out" dot k_h dot k_w dot H_"out" dot W_"out"
$

A full @cnn pipeline also includes other layer types such as pooling, activation functions, batch normalisation, and fully connected layers, but convolutional layers dominate the arithmetic workload: in VGG-19, for example, they account for more than 90% of total operations @SZ15. This thesis therefore focuses exclusively on convolutional layers. The dominance of @mac operations motivates their use as a hardware-agnostic proxy for computational cost @GBC16 and underlies the $"MacOps"$ metric used later in this thesis.

Training additionally requires a *backward pass*, computed via backpropagation @RHW86, where intermediate activations are reused to compute gradients and update weights. This phase increases compute and memory demand substantially relative to inference @GBC16. The implementation supports both full training and inference-only operation with the main campaigns using *full training mode* (forward plus backward pass per frame) for consistent stress conditions, while inference-only mode is used only for high-resource configurations that would otherwise exceed device limits.

