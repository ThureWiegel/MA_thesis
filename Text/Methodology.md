### Measurement Methodology

#### Overview / Intro



#### Study design and experiment flow



#### Data sources / model extraction
- measurmenets more general/applicable. tested layer configs taken from real world DNN architectures.
- Two sources for pupular models to get better coverage: Torchvision/Pytorch and Keras.
- These have built in models, with pretrained weights, flexible in terms of spatial etc.
        - Keras: keras.applications package. Version 3.13       December 2025
        - Pytorch: torchvision.models package. Version 0.24.1   December 2025
- Since spatiality changes underlying layer geometry, all models generated for ImageNet Application (224x224x3)
- Pytorch offers built in summary feature, but incomplete and difficult to parse, not available for keras. Omits padding etc
- Export via ONNX format (explained in theory)
    - torch to onnx built in (torch.export)
    - keras used tf2onnx 1.16.1
- Since ONNX gives node reresentation -> parsing to get layers with Conv type (attach image of nodetree)
    - read out spatial dimensions, padding, kernel size etc. 
        - infer channels from weights
- removal of pointwise layers, 1x1 spatial layers


#### Layer importance analysis, sample rationale



#### Parameter space
This section defines the parameter space explored in the convolution layer measurements. Parameters are divided into two groups, tunable parameters which can be defined by hand and are varied during exploration, and constraint parameters, which are derived from the set test conditions during configuration generation described in Chapter 5.

##### Tunable params
All tunable parameters are specified in the @json manifest provided before each measurment run. They define the convolution layer instance and the operating conditions, as well as set bounds within which the framework generates feasible configuration permutations. Tunable parameters are split into convolution hyperparameters, which define the layer geometry, and hardware parameters, which influence how the computation are mapped to the @fpga:pl.

###### Convolution params
The convolution parameters describe the tensor and kernel geometry used for a measurement. Kernel height/width ($k_h$, $k_w$) define the size of the sliding window. The input spatial dimensions ($H_{in}$, $W_{in}$) define the size of the input feature map. The input and output channel counts ($C_{in}$, $C_{out}$) determine the number of feature maps processed by the layer.

Although $C_{in}$ and $C_{out}$ are tunable, they are practically limited by on-chip memory capacity. As a lower bound on required storage, the kernel weights for the present fp32 convolution implementation alone require

$$
	mem{Byte}_{conv} = C_{in} \cdot C_{out} \cdot k_h \cdot k_w \cdot 4
$$bytes of memory for a forward pass.  Additional memory is required for potential replication and framework overhead. The concrete channel ranges used in the experiments are selected to remain within device-specific SRAM budgets.

###### Hardware params
In addition to the convolution geometry, the framework allows specifying device-level operating parameters. This includes the main operating frequencey $f_{clk}$, which can be used adapt measurements to different target devices and to evaluate sensitivity to operating conditions. The layer can be set to run in inference-only mode, which disables the backward pass and gradient updates. This can reduce memory usage and reflects common deployment usage of accelerators. Finally, 2× DSP multipumping can be enabled, assigning DSP blocks to a dedicated clock domain running at  $2 \times f_{clk}$ to increase effective troughput.

##### Constrained params
Constrained parameters are derived from the tunable parameters during project generation and are limited by device resources. The layers output spatial dimensions are derived from the input size ($H/W$) and the selected kernel ($k$), padding ($P$), and stride ($S$) trough: 
$$H/W_{out} = (H/W_{in}-k_{H/W}+2P_{H/W}) / S$$

The most relevant constrained parameters for performance are the framework-specific parallelism factors of the convolution implementation, denoted here as $P_{in}$, $P_{out}$, and $P_{spatial}$. Channel parallelism determines how many input and/or output channels are processed concurrently, while spatial parallelism determines how many independent spatial positions are computed in parallel. While these values can be fixed for targeted tests, during large-scale measurements they are generated automatically by enumerating all feasible parallelism choices under the platform’s resource constraints.

In particular, configurations are filtered by a DSP fitment condition. Broadly, a configuration is only considered if

$$
DSP_{device} > P_{in} \cdot P_{out} \cdot P_{spatial},
$$

where $DSP_{device}$ is the available DSP budget on the target FPGA (see table XXX ) and the product term approximates the static DSP cost induced by the chosen parallelism factors (excluding fixed overhead and auxiliary logic).


Parallelism is treated as an observed property of each generated configuration and later analyzed as a driver of performance and energy efficiency. Only configurations that satisfy device feasibility constraints (DSP availability, on-chip memory capacity, and framework overhead) are emitted for synthesis and measurement.
#### Experimental design



#### Measurement procedure



#### Data processing, metrics, cleaning etc. (collection script)



#### Validity, Assumptions, Errors, limitations
