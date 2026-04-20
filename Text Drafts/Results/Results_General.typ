= Measurement Results <sec-results>

This chapter presents the results of the automated measurement campaign described in @sec-methodology, covering 1440 baseline configurations across Arria 10 and Agilex 7 device families together with operating mode evaluations on a subset of Arria 10 configurations. Results are organised into four sections: general campaign statistics and convolution layer power characteristics (@sec-general-results), the effect of channel parallelism asymmetry on power draw (@sec-lr-asymmetry), the scaling of power with spatial parallelism (@sec-spatial-par), and the impact of special operating modes (@sec-opmodes). Arria 10 forms the primary measurement platform, providing three certified devices and the full range of baseline, operating mode, and validation runs; Agilex 7 contributes baseline measurements that allow cross-platform comparison of key trends.

== General Results <sec-general-results>

In total, the measurement campaign for this thesis comprised nine full measurement runs across the two device classes. As outlined in @sec-methodology, these runs were split into baseline measurements intended to characterise the overall power characteristics of a wide range of convolution layer configurations, and focused single measurements intended to explore special operating modes of the layer as well as provide validation and data quality checks.
For Arria devices, 80 permutations were tested per available device and run, while on Agilex devices, 120 permutations were tested per available device per run, yielding 240 permutations per run across all devices, for a combined total of 1440 baseline permutations across both device classes. A dedicated validation run was additionally performed on all three Arria 10 devices, re-synthesising and re-measuring a full baseline configuration on each device to assess measurement repeatability across synthesis and measurement cycles. @tab-results-overview-arria and @tab-results-overview-agilex summarise baseline synthesis and test success rates for each device. Synthesis success rates describe the proportion of available bitstreams after compilation, excluding configurations that failed to meet timing, fitting, or routing constraints. Test success rates describe the proportion of valid power measurements obtained from the measurement client, excluding results discarded due to failed communication with the @fpga. 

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
    [Arria1], [240], [240], [100.0], [239], [99.5],
    [Arria2], [240], [238], [99.1],  [234], [97.5],
    [Arria3], [240], [235], [97.9],  [234], [97.5],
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
    [Agilex1], [360], [336], [93.3], [336], [93.3],
    [Agilex2], [360], [313], [86.9], [312], [86.6],
    [*Total*],   [*720*], [*649*], [*90.1*], [*648*], [*90.0*],
  ),
  caption: [Synthesis and test success rates for Agilex 7 baseline measurement runs.],
) <tab-results-overview-agilex>

Arria 10 devices achieved an overall average synthesis success rate of 99.0% and a test success rate of 98.2%. Agilex 7 devices achieved a lower average success rate of 90.1% for synthesis and 90.0% for testing, with the majority of failures occurring on the Agilex2 board. During testing, one Arria device experienced a temporary network disconnect, interrupting one measurement run. As bitstream generation had completed successfully at the point of disconnect, measurements were restarted on the same bitstreams without requiring regeneration, and no configuration data was lost. In a small number of test runs across both device classes, the hardware completion signal was not received by the measurement client within the timeout window; in all such cases the active measurement period had elapsed and the recorded data was retained without modification. In a further subset of runs, the layer start signal failed to register on the device, meaning computation was never initiated; these runs were identified and removed by the $Delta P < 0.3$ W filtering step described in @sec-metrics, as uninitiated layers produce no measurable change in power draw from their idle state.

Per-run campaign duration averaged 956 minutes (15.9 hours) on Arria 10 and approximately 3552 minutes (59.2 hours) on Agilex 7, a 3.7$times$ increase attributable primarily to longer HDL generation and synthesis times on the larger Agilex fabric; hardware testing time was similar in absolute terms across both platforms at approximately 8.2 and 7.3 minutes per permutation respectively.

=== Power Characteristics <sec-power-characteristics>

@tab-power-characteristics summarises the idle and peak active power observed across all devices during the baseline measurement campaign. Arria 10 devices exhibit a mean idle power of 20.80-21.89 W, with an inter-device spread of approximately 1.1 W. Agilex 7 devices show a higher mean idle power of 31.95-34.11 W, reflecting the larger fabric and associated static power draw, with a wider inter-device spread of approximately 2.2 W. Peak active power reached 30.08-32.90 W on Arria 10 and 78.59-79.09 W on Agilex 7, corresponding to the highest-parallelism configurations measured on each platform.

#figure(
  table(
    columns: 4,
    align: (left, center, center, center),
    table.header(
      [*Device*],
      [*Mean Idle Power (W)*],
      [*Peak Active Power (W)*],
      [*Peak $Delta P$ (W)*],
    ),
    [*Arria 10*], [], [], [],
    [Arria 1], [20.80], [30.08], [8.12],
    [Arria 2], [21.89], [32.90], [9.48],
    [Arria 3], [21.12], [31.69], [8.51],
    [*Agilex 7*], [], [], [],
    [Agilex 1], [31.95], [78.59], [37.35],
    [Agilex 2], [34.11], [79.09], [37.16],
  ),
  caption: [Mean idle power, peak active power, and peak power increase per device across baseline measurement runs.],
) <tab-power-characteristics>

@fig-power-scatter-arria, @fig-power-scatter-agilex show measured $Delta P$ plotted against configured @dsp count for all valid Arria 10 and Agilex 7 baseline configurations respectively. $Delta P$ increases consistently with @dsp count, with a linear trend visible across the full utilisation range. Within each @dsp bracket, a spread of $Delta P$ values is observed; this spread is the subject of the detailed analysis in @sec-lr-asymmetry and @sec-spatial-par. @tab-device-stats summarises the full $Delta P$ distribution statistics per device. Of note is the observed measurement cutoff for Agilex devices at $approx 60%$ of available @dsp blocks. This cutoff is not present on Arria devices, indicating device-specific constraints during HDL-generation.

#figure(
  image("../../Graphics/Results/general/power-scatter-arria.png", width: 100%),
  caption: [Measured power increase ($Delta P$) versus @dsp count for all valid baseline configurations on Arria 10 devices. Each point represents one permutation; colours indicate the measurement run (baseline1, baseline2, and baseline3).],
) <fig-power-scatter-arria>

#figure(
  image("../../Graphics/Results/general/power-scatter-agilex.png", width: 100%),
  caption: [Measured power increase ($Delta P$) versus @dsp count for all valid baseline configurations on Agilex 7 devices. Each point represents one permutation; colours indicate the measurement run (baseline1, baseline2, and baseline3).],
) <fig-power-scatter-agilex>

#figure(
  table(
    columns: 4,
    align: (left, center, center, center),
    table.header(
      [*Device*],
      [*$Delta P$ Range (W)*],
      [*Mean $Delta P$ (W)*],
      [*Median $Delta P$ (W)*],
    ),
    [*Arria 10*], [], [], [],
    [Arria 1], [2.05 -- 8.12], [4.24], [4.07],
    [Arria 2], [2.90 -- 9.48], [4.94], [4.70],
    [Arria 3], [0.50 -- 8.51], [2.53], [1.68],
    [*Agilex 7*], [], [], [],
    [Agilex 1], [0.30 -- 37.35], [4.84], [2.46],
    [Agilex 2], [0.30 -- 37.16], [7.52], [7.74],
  ),
  caption: [Per-device $Delta P$ statistics for baseline configurations after $Delta P < 0.3$ W filtering.],
) <tab-device-stats>

Across the three Arria devices, mean $Delta P$ ranges from 2.53 W to 4.94 W, with Arria 2 exhibiting the highest mean, reflecting differences in the parallelism configurations allocated across devices within the shared test run. On Agilex 7, maximum $Delta P$ reaches 37.35 W and 37.16 W respectively. The notably larger gap between mean and median on Agilex 1 (4.84 W vs 2.46 W) indicates a right-skewed $Delta P$ distribution, where a smaller number of high-parallelism configurations pull the mean above the typical value.

=== DSP Utilisation Overhead

@fig-dsp-overhead shows the relationship between configured @dsp count, computed as
$
"DSP" = P_"in" times P_"out" times P_"spatial"
$
and the real design @dsp count reported by Quartus following synthesis, for a representative sample of Arria 10 configurations spanning the full utilisation range. @tab-dsp-overhead-arria provides the corresponding values.

#figure(
  image("../../Graphics/Results/general/fig-dsp-overhead.pdf", width: 88%),
  caption: [Configured versus synthesised @dsp count for representative Arria 10 configurations. The gap between lines represents synthesis overhead not captured by the theoretical estimate.],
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

For configurations with a theoretical @dsp count below approximately 1000, the overhead between theoretical and actual @dsp usage remains broadly consistent, averaging approximately 53 @dsp blocks across the measured range. For the two highest utilisation points (1056 and 1104 @dsp, corresponding to 88.45% and 89.44% device utilisation), the overhead increases substantially to 284 and 251 @dsp respectively. As shown in @sec-power-characteristics, the near-linear relationship between $Delta P$ and @dsp count is preserved across this range, indicating that the overhead does not materially distort the power scaling behaviour.

An equivalent overhead analysis was performed for the Agilex 7 devices; however, the resulting values are anomalous and cannot be interpreted within the same framework. Reported actual @dsp counts deviate from the theoretical estimate in both directions without a consistent trend, including cases where actual utilisation is reported as substantially higher than theoretical and others where it falls to near zero. Neither direction is consistent with the corresponding $Delta P$ measurements, which show a monotonically increasing trend with theoretical @dsp count similar in character to Arria 10.

=== Measurement Repeatability

To assess the repeatability of the measurement framework and the consistency of the layer's hardware implementation, the first baseline configuration set was re-synthesised and re-measured on all three Arria 10 devices in a dedicated validation run. No equivalent validation run was conducted for Agilex 7; repeatability on that platform is inferred from the internal consistency of the $Delta P$ trends across the measurement campaign. @tab-validation-baseline summarises the $Delta P$ statistics for each Arria 10 device across the baseline and repeat runs, along with the absolute mean and median differences.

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
    [*Arria1*], [], [], [], [],
    [Baseline], [2.055], [8.123], [4.260], [4.074],
    [Repeat],   [2.053], [8.113], [4.216], [4.036],
    [Abs. diff], [], [], [0.044], [0.038],
    [*Arria2*], [], [], [], [],
    [Baseline], [2.896], [9.484], [4.942], [4.728],
    [Repeat],   [2.896], [9.288], [4.937], [4.679],
    [Abs. diff], [], [], [0.005], [0.049],
    [*Arria3*], [], [], [], [],
    [Baseline], [0.499], [8.411], [2.530], [1.676],
    [Repeat],   [0.519], [8.506], [2.538], [1.672],
    [Abs. diff], [], [], [0.008], [0.004],
  ),
  caption: [Baseline and repeat validation run power increase statistics per Arria class device, with absolute mean and median differences between runs.],
) <tab-validation-baseline>

Across all three devices, the mean absolute difference between baseline and repeat runs ranges from 0.005 W on Arria2 to 0.044 W on Arria1, with an overall mean of 0.019 W. This is within the average peak-to-peak measurement jitter range reported in @tab-jitter, confirming that run-to-run variation is attributable to measurement noise rather than systematic drift or configuration-level inconsistency. @fig-avg-bin-dsp-repeat further illustrates this consistency by comparing the average $Delta P$ across the full @dsp range for the baseline and repeat runs on Arria 1, showing near-identical trends across the full utilisation range.

#figure(
  image("../../Graphics/Results/general/fig-avg-bin-dsp-repeat.png", width: 88%),
  caption: [Average power increase by @dsp bin for baseline (n = 237) and repeat validation (n = 238) runs on Arria devices.],
) <fig-avg-bin-dsp-repeat>
