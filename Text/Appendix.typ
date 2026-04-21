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
  image("../Graphics/Appendix/ModelsExtracted.png", width: 30%),
  caption: [Convolution layers extracted from popular DNN model libraries using ONNX format, covering a range of layer geometries and parallelism configurations. 
  TODO: replace with table]
)

== List of tested configurations <appendixtested>

#figure(
  image("../Graphics/Appendix/testsFull.png", width: 100%),
  caption: [Summary of the 1440 baseline configurations tested across Arria 10 and Agilex 7, showing the distribution of parallelism parameters and operating mode variants.
  TODO: replace with table ]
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
