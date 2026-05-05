= Appendix

#let appendix(body) = {
  set heading(numbering: "A", supplement: [Appendix])
  counter(heading).update(0)
  body
}
#show: appendix

== Layer Manifest example <appendixmanifest>

#figure(
  image("../Graphics/Appendix/ManifestExample.png", width: 80%),
  caption: [Example layer manifest for a convolution layer, showing the specification of layer parameters, parallelism configurations, and operating mode variants.
  TODO: replace with code block]
)

== Models extracted <appendixmodels>

#figure(
  table(
    columns: 2,
    align: (left, center),
    table.header(
      [*Model family*],
      [*Available models*],
    ),
    [Alexnet], [1],
    [Convnext], [5],
    [Densenet], [4],
    [Efficientnet], [8],
    [EfficientnetV2], [7],
    [Googlenet], [1],
    [InceptionResnetV2], [1],
    [InceptionV3], [2],
    [Maxvit], [1],
    [Mnasnet], [4],
    [Mobilenet], [4],
    [Nasnet], [2],
    [RegnetY], [6],
    [Resnet], [8],
    [Rexsnext], [3],
    [RxgnetX], [5],
    [ShufflenetV2X], [4],
    [Squeezenet], [2],
    [Swin], [3],
    [SwinV2], [3],
    [Vgg], [4],
    [Vit], [4],
    [WideResnet], [2],
    [Xception], [1],
  ),
  caption: [Model families and the number of available extracted models used in the appendix analysis.]
)

== List of tested configurations <appendixtested>

#figure(
  table(
    columns: 8,
    align: (left, center, center, center, center, center, center, left),
    table.header(
      [*Run Name*],
      [*Kernel Size*],
      [*Spatial Dimensions*],
      [*ID*],
      [*Input Channels*],
      [*Output Channels*],
      [*MB cost*],
      [*Modifiers*],
    ),
    [Arria baseline 1], [3x3], [14x14], [-1], [80], [84], [0.23], [full training],
    [], [], [], [-2], [84], [84], [0.24], [],
    [], [], [], [-3], [88], [92], [0.28], [150 Mhz],

    [Arria baseline 2], [3x3], [14x14], [-1], [78], [80], [0.21], [full training],
    [], [], [], [-2], [82], [84], [0.24], [],
    [], [], [], [-3], [88], [90], [0.27], [150 Mhz],

    [Arria baseline 3], [3x3], [14x14], [-1], [88], [88], [0.27], [full training],
    [], [], [], [-2], [90], [90], [0.28], [],
    [], [], [], [-3], [90], [94], [0.29], [150 Mhz],

    [Agilex baseline 1], [3x3], [14x14], [-1], [200], [200], [120], [inference only],
    [], [], [], [-2], [202], [198], [120], [250 Mhz],

    [Agilex baseline 2], [3x3], [14x14], [-1], [210], [195], [120], [inference only],
    [], [], [], [-2], [204], [192], [120], [250 Mhz],

    [Agilex baseline 3], [3x3], [14x14], [-1], [212], [192], [120], [inference only],
    [], [], [], [-2], [206], [192], [120], [250 Mhz],

    [Arria repeatability], [3x3], [14x14], [-1], [80], [84], [0.23], [full training],
    [], [], [], [-2], [84], [84], [0.24], [],
    [], [], [], [-3], [88], [92], [0.28], [150 Mhz],

    [Arria 100MHz], [3x3], [14x14], [-1], [80], [84], [0.23], [full training],
    [], [], [], [-2], [84], [84], [0.24], [],
    [], [], [], [-3], [88], [92], [0.28], [100 Mhz],

    [Arria 200MHz], [3x3], [14x14], [-1], [80], [84], [0.23], [full training],
    [], [], [], [-2], [84], [84], [0.24], [],
    [], [], [], [-3], [88], [92], [0.28], [200 Mhz],

    [Arria baseline inf], [3x3], [14x14], [-1], [80], [84], [0.23], [inf only],
    [], [], [], [-2], [84], [84], [0.24], [],
    [], [], [], [-3], [88], [92], [0.28], [150 Mhz],

    [Arria mp inf], [3x3], [14x14], [-1], [80], [84], [0.23], [inf only],
    [], [], [], [-2], [84], [84], [0.24], [multipumping],
    [], [], [], [-3], [88], [92], [0.28], [150 Mhz],

    [Arria skipcenter inf], [3x3], [14x14], [-1], [80], [84], [0.23], [inf only],
    [], [], [], [-2], [84], [84], [0.24], [skipcenter],
    [], [], [], [-3], [88], [92], [0.28], [150 Mhz],
  ),
  caption: [Summary of the baseline and inference-only configurations tested across Arria 10 and Agilex 7, with channel counts split into input and output columns.]
)

== DSP Utilisation Overhead Data <appendix-dsp-overhead>

#figure(
  table(
    columns: 4,
    align: (center, center, center, center),
    table.header(
      [*Theoretical DSP*],
      [*Actual DSP*],
      [*Device util. (%)*],
      [*Overhead*],
    ),
    [96],   [133],  [8.78],  [37],
    [168],  [188],  [12.41], [20],
    [264],  [316],  [20.86], [52],
    [336],  [433],  [28.58], [97],
    [462],  [491],  [32.41], [29],
    [552],  [656],  [43.30], [104],
    [759],  [797],  [52.61], [38],
    [924],  [986],  [65.08], [62],
    [966],  [1008], [66.53], [42],
    [1056], [1340], [88.45], [284],
    [1104], [1355], [89.44], [251],
  ),
  caption: [Theoretical versus actual @dsp count for representative Arria 10 configurations, with device utilisation as a percentage of the 1515 available @dsp blocks.],
) <tab-dsp-overhead-arria>

== Weighted Asymmetry Overhead by Bracket <appendix-assym-overhead>

#figure(
  table(
    columns: 3,
    align: (center, center, center),
    table.header(
      [*$hat(alpha)$ bracket*],
      [*Avg. watt over min (W)*],
      [*n*],
    ),
    [$[-1.0, -0.8)$], [3.562],  [7],
    [$[-0.8, -0.6)$], [1.603],  [9],
    [$[-0.6, -0.4)$], [1.049],  [34],
    [$[-0.4, -0.2)$], [0.724],  [68],
    [$[-0.2, -0.0)$], [0.371],  [220],
    [$[-0.0,  0.2)$], [0.396],  [255],
    [$[ 0.2,  0.4)$], [0.875],  [66],
    [$[ 0.4,  0.6)$], [1.057],  [36],
    [$[ 0.6,  0.8)$], [1.139],  [11],
    [$[ 0.8,  1.0)$], [2.104],  [5],
  ),
  caption: [Average power overhead and sample count per weighted asymmetry bracket across all Arria 10 baseline configurations.],
) <tab-assym-overhead>
