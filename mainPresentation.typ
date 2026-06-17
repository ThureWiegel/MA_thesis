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
  title: "A Framework for Automated Energy
Measurements of Convolution Layers
implemented on FPGAs",
  authors: "Thure Wiegel",
  info: [],
)

#slide(title: "CNN Acceleration & Energy")[
  - CNNs are the *primary tool* for vision tasks
  - *energy consumption* becomes key constraint with scaling demand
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
  #cols(columns: (1fr, 1fr), gutter: 1em)[
    #framed(title: "Measurement Framework")[
      CI/CD pipeline:
      - JSON manifest → HDL generation
      - Synthesis → bitstream flash
      - Autonomous on-hardware measurement
      - No manual intervention required
    ]
  ][
    #framed(title: "Empirical Dataset")[
      - 1440 convolution layer configurations
      - Two FPGA families: \
        Arria 10 GX 1150, Agilex 7
      - Power ($Delta P$) and energy efficiency ($Delta E_"frame"$) measurements across range of configs
    ]
  ]
]

#title-slide[
  Framework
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

// #slide(title: "Hardware Platforms")[
//   #cols(columns: (1fr, 1fr), gutter: 0.5em)[
//     #framed(title: "Arria 10 GX 1150 --> 3 boards")[
//       - 1515 DSPs, 5.9 MB BRAM
//       - Tested at 150 MHz
//       - Faster to synthesise, limited resources
//     ]
//   ][
//     #framed(title: "Agilex 7 IA-840F --> 2 boards")[
//       - 8528 DSPs, 31.4 MB BRAM
//       - Tested at 250 MHz
//       - Slower to synthesise, larger modern device
//     ]
//   ]
// ]

#title-slide[
  Study Design
]

#slide(title: "Layer Extraction")[
  - Conv layers extracted from all popular networks in *PyTorch* (torchvision v0.24.1) and *Keras* (v3.13)
  - Exported via *ONNX* (Open Neural Network Exchange) → parsed computation graphs for conv nodes
  - Scoped to standard ImageNet input ($224 times 224 times 3$)

  #framed(title: "Key observations across 511 extracted geometries")[
    Layers are generally *symmetric* in channels · *$3 times 3$ kernels* dominate · *small spatial sizes* ($14 times 14, 7 times 7$) most prevalent
  ]
]

#slide(title: "Test Configurations")[
  *Anchor configuration* (most representative geometry):
  #cols(columns: (1fr, 1fr), gutter: 1em)[
    - Arria 10:\ $3 times 3$ kernel\ $14 times 14$ spatial\ *88* in/out channels
  ][
    - Agilex 7:\ $3 times 3$ kernel\ $14 times 14$ spatial\ *200* in/out channels
  ]

  240 permutations $times$ 3 runs = *720 measurements per device family*

  *Telemetry:* JSON via MQTT listener — device name, instantaneous power, cumulative energy, timestamps
]

#slide(title: "Measurement Procedure")[
  #figure(
  image("Graphics/test_phases_gantt.pdf", width: 100%),
)
]

#slide(title: "Framework Validation")[
  #cols(columns: (0.8fr, 1.2fr), gutter: 1em)[
      - Run-to-run $Delta P$ variation: *0.019 W* (within probe jitter)
      - $Delta E_"frame"$ variation: *< 0.4%*
      - Variation within probe jitter — observed trends reflect hardware, not measurement artefacts
  ][
#figure(
  image("Graphics/Results/general/baseline_vs_repeat.pdf", width: 100%),
)
    ]
]

#slide(title: "Framework Validation")[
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
    table.header(
      [*Device*],
      [*Mean Idle Power (W)*],
      [*Peak Active Power (W)*],
    ),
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
    image("Graphics/Results/general/power_increase_by_dsp_Arria.pdf", width: 100%),
  )
]

#slide(title: "Frequency Scaling")[
  #cols(columns: (1fr, 1fr), gutter: 2em)[
    *Effect on power*
    - 100 MHz → 200 MHz: $Delta P$ *+107.6%*
    - Super-linear relative to the $2times$ frequency ratio
    - Likely higher switching activity at tighter timing closure
  ][
    *Effect on energy per frame*
    - $Delta E_"frame"$: only *+3.8%*
    - Doubling $f_"clk"$ halves frame time — nearly cancels the power increase
  ]

  #framed[Frequency is a *throughput lever*, not an efficiency lever. Peak $Delta P$ more than doubles with no compensating energy gain.]
]

#slide(title: "Channel Parallelism Asymmetry")[
  - Asymmetry metric: $hat(alpha) = (Pi_"out" - Pi_"in") \/ (Pi_"out" + Pi_"in") in [-1, 1]$

  #cols(columns: (1fr, 1fr), gutter: 2em)[
    *Absolute analysis*
    - No systematic effect of asymmetry on $Delta E_"frame"$
    - Energy per frame set by *total DSP count*, not how parallelism is split
  ][
    *Mirror-pair analysis* (controlled $Pi_"in" dot Pi_"out" = "const"$)
    - At $|hat(alpha)| > 0.8$, $Pi_"out"$-dominant configs cost more:
    - Arria: *+5.88%* $Delta E_"frame"$
    - Agilex: *+4.79%* $Delta E_"frame"$
    - Consistent with weight-stationary accumulation overhead
  ]
]

#slide(title: "Spatial Parallelism Scaling")[
  - $Delta P$ scales *linearly* with $Pi_"spatial"$ within every fixed channel pair
    - Mean $R^2 = 0.993$ on Arria · $R^2 = 0.864$ on Agilex
  - Per-pair slope scales *quadratically* with $Pi_"in" dot Pi_"out"$ on Arria ($R^2 = 0.988$), nearly linearly on Agilex ($R^2 = 0.900$)
  - Slope range: *26×* across channel pairs

  #framed[$Delta P$ cannot be predicted from $Pi_"spatial"$ alone — all three parallelism factors interact. Spatial scaling is *energy-neutral* per frame.]
]

#slide(title: "Operating Mode: Center Masking")[
  - Omits the center-pixel multiply-accumulate (one of nine kernel operations)

  #cols(columns: (1fr, 1fr), gutter: 2em)[
    *Measured effect*
    - $Delta P$: essentially unchanged (*+0.75%*)
    - $Delta E_"frame"$: *−10.9%*
  ][
    *Why?*
    - Fewer kernel operations → shorter frame time
    - Eliminates associated weight & activation *memory fetches*
    - Memory access dominates CNN energy → large impact per removed operation
  ]

  #framed[Genuine energy efficiency gain at *no resource cost*]
]

#slide(title: "Operating Mode: Multipumping")[
  - Each DSP runs at $2 times f_"clk"$ — halves the required DSP count at identical throughput

  #cols(columns: (1fr, 1fr), gutter: 2em)[
    *Measured effect*
    - $Delta P$: *+24.5%*
    - $Delta E_"frame"$: *+25.4%*
    - Frame throughput: unchanged
  ][
    *Practical role*
    - Frees device capacity for additional layers or wider parallelism
    - Not an efficiency mechanism — a *resource reduction* mechanism
  ]

  #framed[Real power and energy penalty in exchange for halved DSP utilisation]
]

#title-slide[
  Limitations
]

#slide(title: "Limitations")[
  - Scope fixed to *3×3 kernels and 14×14 spatial resolution* — trends not validated for other kernel sizes or spatial dimensions
  - Operating mode experiments (center masking, multipumping) on *Arria 10 only*; Agilex 7 behaviour under those modes unmeasured
  - DSP overhead validation limited to Arria 10 (Quartus primitive reporting differences prevent equivalent Agilex accounting)
  - *Steady-state average power only* — transient startup costs and single-inference energy profiles not captured
  - Dataset biased toward *low-DSP-count* configurations (enumeration produces more combinations at lower utilisation)
  - Asymmetry and spatial scaling findings rest on *statistical analysis* across heterogeneous configurations, not controlled single-variable sweeps
]

// ─── Bibliography ─────────────────────────────────────────────────────────────

#let bib = bibliography("references.bib")
#bibliography-slide(bib)
