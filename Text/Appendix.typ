= Appendix

#let appendix(body) = {
  set heading(numbering: "A", supplement: [Appendix])
  counter(heading).update(0)
  body
}
#show: appendix

== Layer Manifest Example <appendixmanifest>

#figure(
  ```json
{
  "models": [
    {
      "name": "arria-baseline-sc-inf-1",
      "device": "arria10gx1150",
      "shape": [14, 14, 80],
      "right_channels": 84,
      "parameters": {
        "kernel_shape": [3, 3],
        "stride": [1, 1],
        "pre_pads": [1, 1],
        "post_pads": [1, 1],
        "use_multipumping": false,
        "inference_only": true,
        "skipcenter": true
      },
      "time": 240,
      "frequency": 150
    },
  ],
  "filters": {
    "spatial_par": 4
  }
}
  ```,
  caption: [Example layer manifest in JSON format, showing the specification of layer parameters, parallelism configurations, and operating mode variants. The manifest allows for control over the operating frequency, total test time, and filters such as fixed spatial or channel parallelism across all layers.]
)

== Models Extracted <appendixmodels>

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

== List of Tested Configurations <appendixtested>

#figure(
  box(width: 110%)[
    #set text(size: 8pt)
    #table(
      stroke: (y: none, x: 0.5pt),
      columns: 6,
      align: (left, center, center, center, center, left),
      table.vline(x: 4, stroke: none),
    table.hline(),
      table.header(
        [*Run*\ *Name*],
        [*Kernel*\ *Size*],
        [*Spatial*\ *Dimensions*],
        [*Input*\ *Channels*],
        [*Output*\ *Channels*],
        [*Modifiers*],
      ),
    table.hline(),
    [], [], [], [80], [84], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Baseline 1], [3x3], [14x14], [84], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [150 Mhz],
    table.hline(),
    [], [], [], [78], [80], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Baseline 2], [3x3], [14x14], [82], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [90], [150 Mhz],
    table.hline(),
    [], [], [], [88], [88], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Baseline 3], [3x3], [14x14], [90], [90], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [90], [94], [150 Mhz],
    table.hline(),
    [], [], [], [80], [84], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Repeatability], [3x3], [14x14], [84], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [150 Mhz],
    table.hline(),
    [], [], [], [80], [84], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria 100MHz], [3x3], [14x14], [84], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [100 Mhz],
    table.hline(),
    [], [], [], [80], [84], [full training],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria 200MHz], [3x3], [14x14], [84], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [200 Mhz],
    table.hline(),
    [], [], [], [80], [84], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Baseline inference], [3x3], [14x14], [84], [84], [],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [150 Mhz],
    table.hline(),
    [], [], [], [80], [84], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Multipumping inference], [3x3], [14x14], [84], [84], [multipumping],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [150 Mhz],
    table.hline(),
    [], [], [], [80], [84], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [Arria Skipcenter inference], [3x3], [14x14], [84], [84], [skipcenter],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [88], [92], [150 Mhz],
    table.hline(stroke: 1.5pt),
    [Agilex Baseline 1], [3x3], [14x14], [200], [200], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [202], [198], [250 Mhz],
    table.hline(),
    [Agilex Baseline 2], [3x3], [14x14], [210], [195], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [204], [192], [250 Mhz],
    table.hline(),
    [Agilex Baseline 3], [3x3], [14x14], [212], [192], [inference only],
    table.hline(start: 3, end: 5, stroke: luma(75%)),
    [], [], [], [206], [192], [250 Mhz],
    table.hline(),
    )
  ],
  caption: [Summary of the baseline test runs for Arria and Agilex, as well as special operating mode and repeatability test runs on Arria.]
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
