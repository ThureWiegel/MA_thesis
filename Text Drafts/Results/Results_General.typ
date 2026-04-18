== General Results <sec-general-results>

The baseline measurement campaign comprised three test runs on Arria 10 devices and three on Agilex 7 devices, with each Arria device processing 80 permutations per run and each Agilex device processing 120 permutations per run, as described in @sec-methodology. A dedicated validation run was additionally performed on all three Arria devices, re-synthesising and re-measuring the full baseline configuration set on each device independently to assess measurement repeatability across synthesis and measurement cycles. @tab-results-overview-arria and @tab-results-overview-agilex summarise synthesis and test success rates for each device.

#figure(
  table(
    columns: 6,
    align: (left, center, center, center, center, center),
    table.header(
      [*Device*],
      [*Permutations*],
      [*Synth. Succ.*],
      [*Synth. %*],
      [*Tested Succ.*],
      [*Tested %*],
    ),
    [Arria 1], [240], [240], [100.0], [239], [99.5],
    [Arria 2], [240], [238], [99.1],  [234], [97.5],
    [Arria 3], [240], [235], [97.9],  [234], [97.5],
    [*Total*],  [*720*], [*713*], [*99.0*], [*707*], [*98.2*],
  ),
  caption: [Synthesis and test success rates for Arria 10 baseline measurement runs.],
) <tab-results-overview-arria>

#figure(
  table(
    columns: 6,
    align: (left, center, center, center, center, center),
    table.header(
      [*Device*],
      [*Permutations*],
      [*Synth. Succ.*],
      [*Synth. %*],
      [*Tested Succ.*],
      [*Tested %*],
    ),
    [Agilex 1], [360], [336], [93.3], [336], [93.3],
    [Agilex 2], [360], [313], [86.9], [312], [86.6],
    [*Total*],   [*720*], [*649*], [*90.1*], [*648*], [*90.0*],
  ),
  caption: [Synthesis and test success rates for Agilex 7 baseline measurement runs.],
) <tab-results-overview-agilex>

Arria 10 devices achieved an overall synthesis success rate of 99.0% and a test success rate of 98.2%. The small number of synthesis failures on Arria 2 and Arria 3 arose from timing closure issues at the edges of the feasible parallelism space and did not affect the wider configuration set. Agilex 7 devices achieved a lower success rate of 90.1% for synthesis and 90.0% for testing, with the majority of failures occurring on Agilex 2. The larger Agilex fabric increases routing and placement complexity, particularly for high-parallelism configurations, which contributes to the higher failure rate compared to Arria. During testing, one Arria device experienced a temporary disconnect, interrupting one measurement run. As bitstream generation had completed successfully at the point of disconnect, measurements were restarted on the same bitstreams without requiring regeneration, and no configuration data was lost. In a small number of test runs across both device classes, the hardware completion signal was not received by the measurement client within the timeout window; in all such cases the active measurement period had elapsed and the recorded data was retained without modification. In a further subset of runs, the layer start signal failed to register on the device, meaning computation was never initiated; these runs were identified and removed by the $Delta P < 0.3$ W filtering step described in @sec-metrics, as uninitiated layers produce no measurable change in power draw. After filtering, all results with $Delta P < 0.3$ W were excluded from subsequent analysis to limit the impact of measurement noise and jitter on results, as discussed in @sec-metrics.

=== Test Duration

@fig-test-duration shows the cumulative per-run duration breakdown across the three main pipeline phases: HDL generation, synthesis, and hardware testing, for both device classes. Total per-run duration for Arria 10 was approximately 956 minutes (15.9 hours), with hardware testing accounting for the largest share at 68.7% (657 minutes), followed by synthesis at 26.6% (254 minutes) and HDL generation at 4.7% (45 minutes). For Agilex 7, the total per-run duration was approximately 3552 minutes (59.2 hours), representing a 3.7$times$ increase over Arria. Unlike Arria, the dominant phases on Agilex are HDL generation and synthesis, at 32.9% (1171 minutes) and 42.3% (1505 minutes) respectively, with hardware testing accounting for only 24.6% (876 minutes). The increase in generation and synthesis time is attributable to the larger Agilex fabric, which requires more complex routing and placement to achieve timing closure. Hardware testing duration is similar between device classes in absolute terms, reflecting the consistent per-configuration measurement timing defined in @sec-measurement-procedure.

#figure(
  image("../../Graphics/Results/general/fig-test-duration.pdf", width: 88%),
  caption: [Per-run cumulative duration breakdown by pipeline phase for Arria 10 and Agilex 7 device classes. Values in minutes.],
) <fig-test-duration>

=== Power Increase Overview

@fig-power-scatter-arria shows measured power increase ($Delta P$) plotted against synthesised @dsp count for all valid baseline configurations across the three Arria 10 devices. Power increase ranges from near 0 W at the lowest @dsp configurations to a maximum of 9.59 W at the highest utilisation levels. Across all three devices, $Delta P$ increases consistently with @dsp count, with a broadly linear trend visible across the full utilisation range. Within each @dsp bracket, a spread of values is observed, reflecting the influence of parallelism factor composition on power draw beyond the total @dsp count alone. This spread is the subject of the detailed analysis in @sec-lr-asymmetry and @sec-spatial-par. @tab-device-stats summarises the measured power increase statistics per device.

#figure(
  image("../../Graphics/Results/general/power-scatter-arria.png", width: 100%),
  caption: [Measured power increase ($Delta P$) versus synthesised @dsp count for all valid baseline configurations on Arria 10 devices. Each point represents one permutation; colours indicate the measuremnt run (baseline1, baseline2 and baseline3),
) <fig-power-scatter-arria>

#figure(
  table(
    columns: 4,
    align: (left, center, center, center),
    table.header(
      [*Device*],
      [*Power Increase Range (W)*],
      [*Mean Power Increase (W)*],
      [*Median Power Increase (W)*],
    ),
    [*Arria 10*], [], [], [], [],
    [arria1], [2.053 - 8.123], [4.238], [4.066],
    [arria2], [2.896 - 9.484], [4.939], [4.695],
    [arria3], [0.499 - 8.506], [2.534], [1.676],
    [*Agilex 7*], [], [], [], [],
    [agilex1], [0.017 - 37.350], [4.841], [2.455],
    [agilex2], [0.086 - 37.164], [7.523], [7.735],
  ),
  caption: [Per-device power increase statistics for baseline configurations over ],
) <tab-device-stats>

The three Arria devices show mean power increases of 4.238 W, 4.939 W, and 2.534 W respectively, with Arria 2 exhibiting the highest mean, reflecting differences in the parallelism configurations allocated across devices within the shared test run. Agilex 7 devices show substantially higher maximum power increases, reaching 37.350 W and 37.164 W on Agilex 1 and Agilex 2 respectively, reflecting the larger parallelism factors achievable on the higher-capacity platform. The difference in mean and median values between the two Agilex devices (4.841 W vs 7.523 W mean) reflects differences in the parallelism configurations tested across each device's allocated permutation set.

=== DSP Utilisation Overhead

@fig-dsp-overhead shows the relationship between theoretical @dsp count, computed as $P_"in" times P_"out" times P_"spatial"$, and the actual @dsp count reported by Quartus following synthesis, for a representative sample of Arria 10 configurations spanning the full utilisation range. @tab-dsp-overhead-arria provides the corresponding values.

#figure(
  image("../../Graphics/Results/general/fig-dsp-overhead.pdf", width: 88%),
  caption: [Theoretical versus synthesised @dsp count for representative Arria 10 configurations. The gap between lines represents routing, control logic, and pipeline register overhead introduced during synthesis.],
) <fig-dsp-overhead>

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

For configurations with a theoretical @dsp count below approximately 1000, the overhead between theoretical and actual @dsp usage remains broadly consistent, averaging approximately 50 @dsp blocks across the measured range. This overhead reflects control logic, pipeline registers, and routing resources introduced during synthesis that are not captured by the arithmetic @dsp estimate. For the two highest theoretical utilisation points (1056 and 1104 theoretical @dsp, corresponding to 88.45% and 89.44% device utilisation), the overhead increases substantially to 284 and 251 @dsp respectively, reflecting routing congestion and resource competition as the design approaches the device capacity limit.

An equivalent overhead analysis was performed for the Agilex 7 devices; however, the resulting values are anomalous and cannot be interpreted within the same framework. Reported actual @dsp counts deviate from the theoretical estimate in both directions without a consistent trend, including cases where actual utilisation is reported as substantially higher than theoretical and others where it falls to near zero, neither of which is consistent with the corresponding $Delta P$ measurements, which show a monotonically increasing trend with theoretical @dsp count identical in character to Arria 10. The discrepancy is attributed to differences in @dsp primitive reporting between device families in Quartus: the Agilex 7 fabric uses a different DSP block architecture whose resource counting does not map directly onto the theoretical estimate derived from Arria synthesis reports. The Agilex DSP overhead metric is therefore considered inconclusive and is excluded from further analysis. The validity of the Agilex power measurements is not affected by this, as the internal consistency of the $Delta P$ trends confirms that the configured parallelism factors are correctly implemented and exercised during testing.

=== Measurement Repeatability

To assess the repeatability of the measurement framework, a subset of baseline configurations was re-synthesised and re-measured on all three Arria 10 devices in a dedicated validation run. @tab-validation-baseline summarises the mean and median power increase values for each device across the base and repeat runs, along with the absolute mean and median differences.

#figure(
  table(
    columns: 5,
    align: (left, center, center, center, center),
    table.header(
      [*Run*],
      [*$Delta P$ Min (W)*],
      [*$Delta P$ Max (W)*],
      [*Mean (W)*],
      [*Median (W)*],
    ),
    [*Arria 1*], [], [], [], [],
    [Baseline], [2.055], [8.123], [4.260], [4.074],
    [Repeat],   [2.053], [8.113], [4.216], [4.036],
    [Abs. diff], [], [], [0.044], [0.038],
    [*Arria 2*], [], [], [], [],
    [Baseline], [2.896], [9.484], [4.942], [4.728],
    [Repeat],   [2.896], [9.288], [4.937], [4.679],
    [Abs. diff], [], [], [0.005], [0.049],
    [*Arria 3*], [], [], [], [],
    [Baseline], [0.499], [8.411], [2.530], [1.676],
    [Repeat],   [0.519], [8.506], [2.538], [1.672],
    [Abs. diff], [], [], [0.008], [0.004],
  ),
  caption: [Baseline and repeat validation run power increase statistics per Arria 10 device, with absolute mean and median differences between runs.],
) <tab-validation-baseline>

Across all three devices, the mean absolute difference between baseline and repeat runs ranges from 0.005 W on Arria 2 to 0.044 W on Arria 1, with an overall mean of 0.019 W. This is within the average peak-to-peak jitter range reported in @tab-jitter, confirming that run-to-run variation is attributable to measurement noise rather than systematic drift or configuration-level inconsistency. @fig-avg-bin-dsp-repeat further illustrates this consistency by comparing the average $Delta P$ across 50-@dsp-wide bins for the baseline and repeat runs on Arria 1, showing near-identical trends across the full @dsp utilisation range.

#figure(
  image("../../Graphics/Results/general/fig-avg-bin-dsp-repeat.png", width: 88%),
  caption: [Average power increase in 50-@dsp-wide bins for baseline (n = 237) and repeat validation (n = 238) runs on Arria 1. The two lines are nearly indistinguishable across the full @dsp range, confirming measurement repeatability.],
) <fig-avg-bin-dsp-repeat>
