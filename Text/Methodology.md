### Measurement Methodology

#### Overview / Intro



#### Study design and experiment flow



#### Data sources / model extraction



#### Layer importance analysis, sample rationale



#### Parameter space
This chapter defines the parameter space explored in the convolution layer measurements. The parameters are divided into tunable parameters, which can be defined by hand and are varied during exploration, and constraint parameters, which are derived from the set test conditions during configuration generation described earlier.
##### Tunable params
All tunable parameters are defined in the @json manifest. These influence the main parameters of the convolution operation and form the bounds for inter-layer configurations permutations. They can be further split into two groups, convolution parameters which define the dimensions and behaviour of the calculations, and hardware parameters which influence how set calculations are mapped to the @fpga:pl. 
###### Convolution params
The convolution operation (formula). Here Kernel H/W set the dimension of the sliding window. Height/Width describe the spatial dimension of the input and output image provided to the convolution. Cin/Cout denote the number of input and output channels. These main parameters are used together with configurable stide/padding 
###### hardware params
In addition to the convolution operation configurability, the framework allows lets the user define certain behaviour on a device level. This includes the operating frequencey of the main hardware components, which can be used to adapt the framework to different devices and test layers across more operating onditions. The convolution layer can also be set to run in inference only mode. Doing this skips the layers backwards pass and gradient updates, reducing memory usage and simulating applied usage of the accelerator. Lastly, 2x multipumping can be enabled for the DSP Blocks, which increases their throughput by assigning them a seperate clock domain running at twice the defined main frequency.
##### Constrained params
Constraint parameters are derived from the tunable parameters provided in the manifest during project file generation. As mentioned, the framework is configured to generate a specified number of layer permutations that fit withing the hardware resources available. 
The layers output spatial dimension is derived trough (formula) from the layers input dimension, the kernel size, padding and stride. The most interesting parameters and the ones directly impacting performance is the layer parallelism, par_input_channels, par_output_channels, par_spatial. Channel parallelism allows for parallel computation of channels/channel_par (element natural?)channels at once, by using dsp resources in parallel for forward and backward passes. Spatial parallelism allows for splitting of the spatial diensions by line into image_width/spatial_par (element natural?) segments computing in parallel. The total static DSP block cost of each configuration is limited by (device_dsp > n_par * out_par * static_par).
#### Experimental design



#### Measurement procedure



#### Data processing, metrics, cleaning etc. (collection script)



#### Validity, Assumptions, Errors, limitations
