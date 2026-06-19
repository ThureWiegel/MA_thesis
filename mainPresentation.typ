#import "@preview/typslides:1.3.3": *

// Project configuration
#show: typslides.with(
  ratio: "16-9",
  theme: rgb("#18997e"),
  font: "Fira Sans",
  font-size: 20pt,
  link-style: "color",
  show-progress: true,
)

// The front slide is the first slide of your presentation
#front-slide(
  title: text(size: 28pt)[A Framework for Automated Energy
    Measurements of Convolution Layers
    implemented on FPGAs],
  authors: "Thure Wiegel - Master's Thesis Defense",
  info: [],
)

#slide(title: "CNN Acceleration & Energy")[
  - CNNs are a *primary tool* for vision tasks
  - *Energy consumption* becomes key constraint with scaling demand
  - FPGA acceleration popular research field
    - Reconfigurable
    - Energy efficient
]

#slide(title: "Problem Statement")[
  - FPGA CNN acceleration research is almost entirely *throughput-focused*
  - Unified metrics exist (e.g. MLPerf), results *not directly comparable* across studies
  - Energy measurements reported at *network level*

  #framed[No systematic, layer-level framework exists for quantifying how hardware mapping choices affect energy efficiency]
]

#slide(title: "Research Questions")[
  + How is active power draw and energy efficiency of convolution layers affected by *hardware parallelism factors* ($Pi_"in_channels"$, $Pi_"out_channels"$, $Pi_"spatial"$)?

  + Is there a relationship between *input/output channel parallelism asymmetry* and layer power/energy?

  + How do *operating modes* like multipumping, center masking, and layer operating frequency affect layer power/energy?
]


#slide(title: "Contributions")[
  #cols(columns: (0.8fr, 1fr), gutter: 0.5em)[
    #framed(title: "Measurement Framework")[
      CI/CD pipeline:
      - Layer description -> HDL -> synthesis
      - Autonomous on-hardware measurement
      - No manual intervention required
    ]
  ][
    #framed(title: "Empirical Dataset")[
      - 1440 convolution layer measurements
      - Two FPGA families: \
        - Arria 10 GX 1150\
        - Agilex 7
      - Power ($Delta P$) and energy efficiency ($Delta E_"frame"$) measurements across range of configs
    ]
  ]
]

#title-slide[
  Framework
]

#slide(title: "Simulated/Measured power discrepancy")[
  #cols(columns: (0.7fr, 0.7fr), gutter: 1em)[
    #figure(
      image("Graphics/Results/general/scatter_total.pdf", width: 100%),
    )
  ][
    #figure(
      image("Graphics/Results/general/scatter_increase.pdf", width: 100%),
    )
  ]
]

// framework procedure overview, main phases

#slide(title: "Framework Pipeline")[
  #figure(
    image("Graphics/Presentation/FrameworkNative.drawio.png", width: 70%),
  )
  + *JSON manifest* defines the layer configuration to test
]

#slide(title: "Framework Pipeline")[
  #figure(
    image("Graphics/Presentation/FrameworkGeneration.drawio.png", width: 70%),
  )

  + *HDL generation* enumerates all valid hardware mapping configurations per layer configuration
  + *CI/CD child jobs* spawn per configuration, handle synthesis and bitstream collection
]

#slide(title: "Framework Pipeline")[
  #figure(
    image("Graphics/Presentation/FrameworkMeasuring.drawio.png", width: 70%),
  )
  + *Hardware test jobs* flash bitstreams to devices and run autonomous measurements
    - Device control via CCI (Command & Control Interface)
    - Seed, timing, and completion flags only communication
    - No host interaction during test provides a clean, uncontaminated power signal
]

// Measurment procedure details


#slide(title: "Active Measurement Procedure (hardware view)")[
  #figure(
    image("Graphics/Presentation/WaveformAnnotated.png", width: 100%),
  )
  #cols(columns: (1fr, 1fr), gutter: 1em)[
    - *1* Master seed transmitted
    - *2* Parameter generation (Kernel weight RNGs start)
    - *3* Start signal transmitted (image data RNGs start)
  ][
    - *4* Completed frames counted (according to transmitted measurement time)
    - *5* Finish flag set
  ]
]

// Hardware platforms supported



#title-slide[
  Study Design
]



#slide(title: "Test Configurations")[
  *Anchor configuration* (most representative geometry):
  #cols(columns: (1fr, 1fr), gutter: 1em)[
    - Arria 10:\ $3 times 3$ kernel\ $14 times 14$ spatial\ *88* in/out channels
  ][
    - Agilex 7:\ $3 times 3$ kernel\ $14 times 14$ spatial\ *200* in/out channels
  ]

  240 permutations $times$ 3 runs = *720 measurements per device family*

  *Telemetry:* JSON via MQTT listener: device name, instantaneous power, cumulative energy, timestamps
]

#slide(title: "Measurement Procedure")[
  #figure(
    image("Graphics/test_phases_gantt.pdf", width: 100%),
  )
]

#slide(title: "Framework Validation")[
  #cols(columns: (0.8fr, 1.2fr), gutter: 1em)[
    - Average run-to-run $Delta P$ variation: *0.019 W* (within probe jitter)
    - Average $Delta E_"frame"$ variation: *< 0.4%*
    - Observed trends reflect hardware, not measurement artefacts
  ][
    #figure(
      image("Graphics/Results/general/baseline_vs_repeat.pdf", width: 100%),
    )
  ]
]



#slide(title: "General Energy Trends")[
  #cols(columns: (1.2fr, 1fr), gutter: 1em)[
    #figure(
      image("Graphics/Presentation/idleVactive.pdf", width: 100%),
    )
  ][
    #{
      show table.cell: set text(size: 14pt)

      table(
        columns: 3,
        align: (left, center, center, center),
        table.header([*Device*], [*Mean Idle Power (W)*], [*Peak Active Power (W)*]),
        [*Arria 10*], [], [],
        [Device 1], [21.12], [30.06],
        [Device 2], [21.99], [30.68],
        [Device 3], [21.58], [30.34],
        [*Agilex 7*], [], [],
        [Device 1], [31.95], [78.59],
        [Device 2], [34.11], [79.09],
      )
    }
  ]
]

#slide(title: "General Energy Trends")[

  #figure(
    image("Graphics/Results/general/joule_per_frame_by_dsp.pdf", width: 100%),
  )
]

#slide(title: "Frequency Scaling")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - 100 MHz -> 200 MHz: $Delta P$ *+107.6%*
    - Super-linear - exceeds simple $P prop f$ model
    - $Delta E_"frame"$: *+3.8%* increase

    #framed[Frequency improves *throughput*, not efficiency]
  ][
    #figure(
      image("Graphics/Results/general/100v200sweep.pdf", width: 100%),
    )
  ]
]

#slide(title: "Channel Parallelism Asymmetry")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - $Delta E_"frame"$ shows *no systematic effect* of asymmetry
    - Energy per frame set by *total DSP count*, not the split between $Pi_"in"$ and $Pi_"out"$
  ][
    #figure(
      image("Graphics/Results/lr assym/LR_joule_per_asssymmetry.pdf", width: 100%),
    )
  ]
]

#slide(title: "Mirror Pairs Asymmetry Analysis")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - Controlled comparison: same $Pi_"in" dot Pi_"out"$
      - fixed $Pi_"spatial"$
      - device
      - test run

    - $Pi_"out"$-dominant costs more at $|hat(alpha)| > 0.8$:
      - Arria: *+5.88%* $Delta E_"frame"$
      - Agilex: *+4.79%* $Delta E_"frame"$
  ][
    #figure(
      image("Graphics/Results/lr assym/left_right_heavy_diff.pdf", width: 100%),
    )
  ]
]

#slide(title: "Spatial Parallelism Scaling")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - $Delta P$ scales *linearly* with $Pi_"spatial"$ within every channel pair
    - Mean $R^2 = 0.993$ (Arria), $R^2 = 0.864$ (Agilex)
    - Throughput scales equally -> *energy-neutral* per frame
  ][
    #figure(
      image("Graphics/Results/spatial/spatial_scaling_example.pdf", width: 100%),
    )
  ]
]



#slide(title: "Operating Mode: Center Masking")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - Omits center-pixel MAC (1/9 kernel ops)
    - $Delta P$: minor penalty (*+0.75%*)
    - $Delta E_"frame"$: *−10.9%*
    - $approx$ 11.1% fewer operations, reduction scales as expected

    #framed[Tradeoff: Efficiency vs Accuracy]
  ][
    #figure(
      image("Graphics/Results/Special opmodes/baseline_vs_sc.pdf", width: 100%),
    )
  ]
]

#slide(title: "Operating Mode: Multipumping")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - DSPs run at $2 times f_"clk"$ -> halves DSP count at same throughput
    - $Delta P$: *+24.5%*
    - $Delta E_"frame"$: *+25.4%*

    #framed[*Resource lever*, frees DSPs under energy penalty]
  ][
    #figure(
      image("Graphics/Results/Special opmodes/baseline_vs_mp.pdf", width: 100%),
    )
  ]
]

#title-slide[
  Conclusion
]

#slide(title: "Conclusion")[
  #cols(columns: (1fr, 1fr), gutter: 0.1em)[
    #framed(title: "Limitations")[
      - Scope fixed to *$3 times 3$ kernels and $14 times 14$ spatial resolution*
      - Operating mode experiments on *Arria 10 only*
      - Dataset biased toward *low-DSP-count*
    ]
  ][
    #framed(title: "Future Work")[
      - Extend to more layer geometries, device families, and operating modes
      - Expand framework support (e.g. pointwise, quantized layers etc.)
      - Add explicit layer definitions to manifest
      - Implement layer level penalties according to energy trends
    ]

  ]
]

#title-slide[
  Thanks for listening!
]


#let bib = bibliography("references.bib")
// #bibliography-slide(bib)

#slide(title: "Appendix - Layer Extraction")[
  - Conv layers extracted from all popular networks in *PyTorch* (torchvision v0.24.1) and *Keras* (v3.13)
  - Exported via *ONNX* (Open Neural Network Exchange) -> parsed computation graphs for Conv2D nodes
  - Scoped to standard ImageNet input ($224 times 224 times 3$)

  #framed(title: "Key observations across 511 extracted geometries")[
    Layers are generally *symmetric* in channels · *$3 times 3$ kernels* dominate · *small spatial sizes* ($14 times 14, 7 times 7$) most prevalent
  ]
]

#slide(title: "Appendix - Framework Validation")[
  #cols(columns: (0.8fr, 1.2fr), gutter: 1em)[
    - *Arria 10:* 97.9% - ~16 h per run
    - *Agilex 7:* 89.0% - ~59 h per run
    - Failures from routing/resource contention; handled gracefully without interrupting the campaign
  ][
    #figure(
      image("Graphics/Presentation/testDuration.pdf", width: 110%),
    )
  ]
]

#slide(title: "Appendix - Hardware Platforms")[
  #cols(columns: (1fr, 1fr), gutter: 0.5em)[
    #framed(title: "Arria 10 GX 1150 --> 3 boards")[
      - 1515 DSPs, 5.9 MB BRAM
      - Tested at 150 MHz
      - Faster to synthesise, limited resources
    ]
  ][
    #framed(title: "Agilex 7 IA-840F --> 2 boards")[
      - 8528 DSPs, 31.4 MB BRAM
      - Tested at 250 MHz
      - Slower to synthesise, larger modern device
    ]
  ]
]

#slide(title: "Appendix - Manifest example")[
#show raw.where(block: true): set text(0.6em)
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
```
]

#slide(title: "Appendix - Spatial Parallelism scaling with DSP")[
  #cols(columns: (0.75fr, 1.25fr), gutter: 1em)[
    - Per-pair slope varies across channel pairs (Arria)
    - effectively linear relationship for Agilex

  ][
    #figure(
      image("Graphics/Results/spatial/spatial_slope_vs_lr_dsp_count.pdf", width: 100%),
    )
  ]
]

#slide(title: "Appendix - Full test list")[
  #figure(
    image("Graphics/testsFull.png", width: 100%),
  )
]
