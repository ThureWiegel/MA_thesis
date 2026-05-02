= Measurement Results <sec-results>

This chapter presents the results of the automated measurement campaign described in @sec-methodology, covering 1440 baseline configurations across Arria 10 and Agilex 7 device families together with operating mode evaluations on a subset of Arria 10 configurations. Results are organised into four sections: general campaign statistics and convolution layer power characteristics (@sec-general-results), the effect of channel parallelism asymmetry on power draw (@sec-lr-asymmetry), the scaling of power with spatial parallelism (@sec-spatial-par), and the impact of special operating modes (@sec-opmodes). Arria 10 forms the primary measurement platform, providing three certified devices and the full range of baseline, operating mode, and validation runs; Agilex 7 contributes baseline measurements that allow cross-platform comparison of key trends.

== General Results <sec-general-results>

In total, the measurement campaign for this thesis comprised 12 full measurement runs across the two device classes. As outlined in @sec-methodology, these runs were split into baseline measurements intended to characterise the overall power characteristics of a wide range of convolution layer configurations, and focused single measurements intended to explore special operating modes of the layer as well as provide validation and data quality checks.
For Arria devices, 80 permutations were tested per available device and run, while on Agilex devices, 120 permutations were tested per available device per run, yielding 240 permutations per run across all devices, for a combined total of 1440 baseline permutations across both device classes. A dedicated validation run was additionally performed on Arria 10 devices, re-synthesising and re-measuring a full baseline configuration on each device to assess measurement repeatability across synthesis and measurement cycles. Additionally, two frequency sweeps were performed on Arria 10 devices to assess the performance scaling of the layer for different operating clock frequencies. 
@tab-results-overview-arria and @tab-results-overview-agilex summarise baseline synthesis and test success rates for each device. Synthesis success rates describe the proportion of available bitstreams after compilation, excluding configurations that failed to meet timing, fitting, or routing constraints. Test success rates describe the proportion of valid power measurements obtained from the measurement client, excluding results discarded due to failed communication with the @fpga. 

#figure(
  table(
    columns: 6,
    align: (left, center, center, center, center, center),
    table.header(
      [*Arria 10*],
      [Permutations],
      [Synth. Succ.],
      [*Synth. %*],
      [Tested Succ.],
      [*Tested %*],
    ),
    [Run 1], [240], [237], [98.75], [236], [98.33],
    [Run 2], [240], [236], [98.33],  [231], [96.25],
    [Run 3], [240], [239], [99.58],  [238], [99.17],
    [Total],  [720], [712], [*98.89*], [705], [*97.92*],
  ),
  caption: [Synthesis and test success rates for Arria 10 baseline measurement runs.],
) <tab-results-overview-arria>
\
#figure(
  table(
    columns: 6,
    align: (left, center, center, center, center, center),
    table.header(
      [*Agilex 7*],
      [Permutations],
      [Synth. Succ.],
      [*Synth. %*],
      [Tested Succ.],
      [*Tested %*],
    ),
    [Run 1], [240], [216], [90.00], [216], [90.00],
    [Run 2], [240], [201], [80.72], [200], [80.32],
    [Run 3], [240], [232], [96.67], [232], [96.67],
    [Total],   [720], [649], [*89.13*], [648], [*89.00*],
  ),
  caption: [Synthesis and test success rates for Agilex 7 baseline measurement runs.],
) <tab-results-overview-agilex>
\
Arria 10 devices achieved an overall synthesis success rate of 98.89% and a test success rate of 97.92%. Agilex 7 devices achieved a lower average success rate of 89.13% for synthesis and 89.00% for testing. During testing, one Arria device experienced a temporary network disconnect, interrupting one measurement run. As bitstream generation had completed successfully at the point of disconnect, measurements were restarted on the same bitstreams without requiring regeneration, and no configuration data was lost. In a small number of test runs across both device classes, the hardware completion signal was not received by the measurement client within the timeout window; in all such cases the active measurement period had elapsed and the recorded data was retained without modification. In a further subset of runs, the layer start signal failed to register on the device, meaning computation was never initiated; these runs were identified and removed by the $Delta P < 0.3$ W filtering step described in @sec-metrics, as uninitiated layers produced no measurable change in power draw from their idle state.

Per-run campaign duration averaged 956 minutes ($approx$ 15.9 hours) on Arria 10 and 3552 minutes ($approx$ 59.2 hours) on Agilex 7, a 3.7$times$ increase attributable primarily to longer @hdl generation and synthesis times on the larger Agilex fabric; hardware testing duration was comparable in absolute terms across both platforms at approximately 8.2 and 7.3 minutes per permutation respectively.

=== Power Characteristics <sec-power-characteristics>

To characterise inter-device measurement variability, a validation run was performed that tested the same configuration on all available devices of each class. @tab-power-characteristics summarises the resulting idle and peak active power observed during this validation run. Arria 10 devices exhibited a mean idle power of 21.12-21.99 W, with an inter-device spread of approximately 0.87 W. Agilex 7 devices showed a higher mean idle power of 31.95-34.11 W, reflecting the larger fabric and associated static power draw, with a wider inter-device spread of approximately 2.2 W. Peak active power reached 30.06-30.68 W on Arria 10 and 78.59-79.09 W on Agilex 7, corresponding to the highest-parallelism configurations measured on each platform.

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
    [Device 1], [21.12], [30.06], [4.25],
    [Device 2], [21.99], [30.68], [4.16],
    [Device 3], [21.58], [30.34], [4.25],
    [*Agilex 7*], [], [], [],
    [Device 1], [31.95], [78.59], [37.35],
    [Device 2], [34.11], [79.09], [37.16],
  ),
  caption: [Mean idle power, peak active power, and peak power increase per device across baseline measurement runs.],
) <tab-power-characteristics>
\
@fig-power-scatter-arria and @fig-power-scatter-agilex show measured $Delta P$ plotted against their configured @dsp count for all valid Arria 10 and Agilex 7 baseline configurations respectively. $Delta P$ increases consistently with @dsp count, with a linear trend visible across the full utilisation range. Within each @dsp bracket, a proportional spread of $Delta P$ values is observed. @tab-device-stats summarises the full $Delta P$ distribution statistics per device. Of note is the observed measurement cutoff for Agilex devices at $approx 60%$ of available @dsp blocks. This cutoff is not present on Arria devices, indicating device-specific constraints during HDL-generation.

#figure(
  image("../Graphics/Results/general/power-scatter-arria.pdf", width: 100%),
  caption: [Measured power increase ($Delta P$) versus @dsp count for all valid baseline configurations on Arria 10 devices. Each point represents one permutation; colours indicate the measurement run (baseline1, baseline2, and baseline3).],
) <fig-power-scatter-arria>
\
#figure(
  image("../Graphics/Results/general/power-scatter-agilex.pdf", width: 100%),
  caption: [Measured power increase ($Delta P$) versus @dsp count for all valid baseline configurations on Agilex 7 devices. Each point represents one permutation; colours indicate the measurement run (baseline1, baseline2, and baseline3).],
) <fig-power-scatter-agilex>
\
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
\
Across both devices, the measured energy consumption per frame $E_"frame"$ as defined in @sec-metrics ranges from $approx 0.22 J/"frame"$ to $approx 0.0064 J/"frame"$ for Arria devices. On Agilex devices, $E_"frame"$ ranges from $approx 10.11 J/"frame"$ to $approx 0.0049 J/"frame"$. On both devices, The energy cost per frame is monotonically decreasing with higher resourece utilization, indicating higher operating efficiency near full device utilization. @fig-joule-frame-arria illustrates this relationship for Arria 10 devices, showing the near exponential trend of decreasing $E_"frame"$ with increasing @dsp count. The same trend is observed on Agilex 7 devices, albeit with a steeper initial decline and a more pronounced tail at high @dsp counts, reflecting the higher absolute power draw and increased device energy consumption overhead.

#figure(
  image("../Graphics/Results/general/joule-frame-arria.pdf", width: 100%),
  caption: [Measured energy efficiency in J/frame for Arria devices, across the measured @dsp range.],
) <fig-joule-frame-arria>

=== DSP Utilisation Overhead

@fig-dsp-overhead shows the relationship between configured @dsp count, computed as
$
"DSP" = P_"in" times P_"out" times P_"spatial"
$
and the real design @dsp count reported by Quartus following synthesis, for a representative sample of Arria 10 configurations spanning the full utilisation range. The full set of values is tabulated in @appendix-dsp-overhead.

#figure(
  image("../Graphics/Results/general/dsp_overhead_comparison.pdf", width: 88%),
  caption: [Configured versus synthesised @dsp count for representative Arria 10 configurations. The gap between lines represents synthesis overhead not captured by the theoretical estimate.],
) <fig-dsp-overhead>
\
For configurations with a configured @dsp count below approximately 1000, the overhead between theoretical and actual @dsp usage remains consistent, averaging approximately 53 @dsp blocks across the measured range. For the two highest utilisation points (1056 and 1104 @dsp, corresponding to 88.45% and 89.44% device utilisation), the overhead increases substantially to 284 and 251 @dsp respectively. As shown in @sec-power-characteristics, the near-linear relationship between $Delta P$ and @dsp count is preserved across this range, indicating that the overhead does not materially distort the power scaling behaviour.

An equivalent overhead analysis was performed for the Agilex 7 devices; however, the resulting values are anomalous and cannot be interpreted within the same framework. Reported synthesised @dsp counts deviate from the theoretical estimate in both directions without a consistent trend, including cases where actual utilisation is reported as substantially higher than theoretical and others where it falls to near zero. Neither direction is consistent with the corresponding $Delta P$ measurements, which show a monotonically increasing trend with theoretical @dsp count similar in character to Arria 10.

=== Measurement Repeatability

power : as shown
energy: 0.25% absolute difference in bin energy consumption

To assess the repeatability of the measurement framework and the consistency of the layer's hardware implementation, the first baseline configuration set was re-synthesised and re-measured on all Arria 10 devices in a dedicated validation run. No equivalent validation run was conducted for Agilex 7; repeatability on that platform is inferred from the internal consistency of the $Delta P$ trends across the measurement campaign. @tab-validation-baseline summarises the $Delta P$ statistics for each Arria 10 device across the baseline and repeat runs, along with the absolute mean and median differences.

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
\

Across all three devices, the mean absolute difference between baseline and repeat runs ranges from 0.005 W on Arria2 to 0.044 W on Arria1, with an overall mean of 0.019 W. This is within the average peak-to-peak measurement jitter range reported in @tab-jitter, confirming that run-to-run variation is attributable to measurement noise rather than systematic drift or configuration-level inconsistency. @fig-avg-bin-dsp-repeat further illustrates this consistency by comparing the average $Delta P$ across the full @dsp range for the baseline and repeat runs, showing near-identical trends across the full utilisation range. Minor deviations from the linear power-increase trend are caused by the randomized permutation-generation pipeline, which does not guarantee uniform representation across the full @dsp range. As a result, some bins contain fewer samples than others, which can shift bin-wise average power away from the overall trend.

#figure(
  image("../Graphics/Results/general/baselineVrepeat.svg", width: 88%),
  caption: [Average power increase by @dsp bin for baseline (n = 237) and repeat validation (n = 238) runs on Arria devices.],
) <fig-avg-bin-dsp-repeat>
\


=== Frequency Scaling

Two separate frequency-scaling experiments were conducted on Arria 10 devices. In both cases, the first baseline configuration was remeasured at 100 MHz and 200 MHz, compared with the 150 MHz operating frequency used for the main measurement campaign and other auxiliary tests. @fig-avg-bin-freq-sweep summarises the measured energy efficiency at these operating points. Across the two sweeps, the higher-frequency measurements consistently exhibit lower energy efficiency, with an average offset of approximately $0.0012$ J/frame between the 100 MHz and 200 MHz runs. Restricted to the more stable @dsp $> 300$ range, this corresponds to an average efficiency difference of approximately 11.6% between 100 MHz and 200 MHz.

The same pattern is reflected in the power measurements: the absolute $Delta P$ offset remains close to 89%, rather than the 100% expected under ideal linear scaling with frequency. This indicates a non-linear relationship between operating frequency and measured power over the tested range.

#figure(
  image("../Graphics/Results/general/100V200MHz.pdf", width: 88%),
  caption: [Average Joule/frame for first baseline configuration, at 100 MHz, 150 MHz, and 200 MHz.],
) <fig-avg-bin-freq-sweep>


Energy 200MHZ - average approx 107.512% increase over 100MHz energy per frame




== Left/Right Channel Parallelism Asymmetry <sec-lr-asymmetry>

Within the baseline measurement set, each configuration is characterised by a pair of channel parallelism factors $(P_"in", P_"out")$ that jointly determine the number of input and output channels processed concurrently. For a fixed @dsp budget, these two parameters can be assigned in many different ways: a balanced split ($P_"in" = P_"out"$) or an asymmetric one favouring either the input ($P_"in" > P_"out"$) or output ($P_"out" > P_"in"$) side. This section investigates whether and to what degree such asymmetry affects power draw beyond what is accounted for by @dsp count alone.

To isolate the effect of asymmetry from the confounding influence of total @dsp usage, a power overhead metric is computed for each configuration relative to the lowest-power configuration within the same @dsp group and device. Specifically, for each configuration $i$ with active power $P_i$ belonging to @dsp group $g$ on device $d$, the power overhead is defined as:

$
Delta P_i = P_i - min_(j in g,d) P_j
$

This metric expresses the excess power above the group minimum in watts, giving the additional power draw of each configuration relative to the most efficient configuration at the same @dsp level. Asymmetry is quantified using a weighted asymmetry factor $hat(alpha)$ that combines the relative imbalance between $P_"in"$ and $P_"out"$ with the absolute size of the parallelism pair:

$
hat(alpha) = ((P_"out" - P_"in") / (P_"out" + P_"in")) times (P_"in" times P_"out"), quad hat(alpha) in [-1, 1]
$

The product $(P_"in" times P_"out")$ scales the raw relative imbalance by the channel-parallelism @dsp count, giving greater weight to asymmetries that occur across large parallelism pairs. The result is scaled to $[-1, 1]$ by dividing by the maximum observed absolute value across the dataset. This formulation ensures that a large but extreme split, for example $(P_"in" = 2, P_"out" = 44)$, scores higher than the same relative imbalance across a small pair such as $(P_"in" = 1, P_"out" = 2)$, reflecting the greater hardware impact of the former. Negative $hat(alpha)$ indicates $P_"in"$-dominant (left-heavy) configurations, positive $hat(alpha)$ indicates $P_"out"$-dominant (right-heavy) ones, and perfectly balanced configurations have $hat(alpha) = 0$ regardless of pair size.

=== Overhead Distribution Across Asymmetry Range

@fig-norm-assym-lr-diff shows the average power increase as a function of binned absolute normalized asymmetry $|hat(alpha)|$, plotted separately for all three Arria 10 devices. Across devices, power rises with increasing asymmetry magnitude: near-balanced configurations ($|hat(alpha)| approx 0.05$) are around 1.8-3.7 W, while highly asymmetric configurations ($|hat(alpha)| approx 0.95$) reach around 7.3-8.4 W. Although individual bins show local variation, the overall trend is increasing on all devices, indicating that larger channel imbalance is associated with higher power draw.
#figure(
  image("../Graphics/Results/lr assym/norm-assym-left-right-diff.png", width: 88%),
  caption: [Average power increase versus binned absolute normalized asymmetry factor $|hat(alpha)|$ for Arria 10 devices. All three device curves show an overall rise from low asymmetry to high asymmetry, with minor bin-to-bin fluctuations.],
) <fig-norm-assym-lr-diff>
\

The per-bracket average overhead and sample counts are listed in @appendix-assym-overhead.

The sample distribution in @tab-assym-overhead itself reflects the structure of the parallelism space: the two central brackets contain 475 of the 711 valid configurations, while the four extreme brackets ($|hat(alpha)| > 0.6$) together contain only 32. This concentration near balanced splits arises from the divisor structure of the channel counts: moderate $P_"in"$ and $P_"out"$ values are more numerous, whereas extreme splits require one factor to be very small relative to the other, which is only achievable for a small number of divisor combinations. Therefore the extreme-bracket averages are based on fewer samples.

// @fig-norm-assym-overmin shows the per-configuration power overhead values and per-device smoothed trend lines. The U-shape is visible in the trend lines for all three devices, with Arria 2 consistently showing higher absolute overhead than Arria 1 and Arria 3 throughout the range. This device-level offset reflects the difference in configuration sets allocated to each device rather than a hardware-specific effect, as the trend shape is consistent across all three.

// #figure(
//   image("../Graphics/Results/lr assym/norm-assym-overmin.png", width: 92%),
//   caption: [Power overhead versus weighted asymmetry factor $hat(alpha)$ for all valid Arria 10 baseline configurations. Individual points are shown with transparency; solid lines show per-device smoothed trends.],
// ) <fig-norm-assym-overmin>

=== Directional Asymmetry: Output-Channel Dominance

To further quantify differences between $P_"in"$-heavy and $P_"out"$-heavy configurations, a mirror pair analysis was performed: for each pair of configurations sharing the same @dsp count, spatial parallelism factor, and device, but with $P_"in"$ and $P_"out"$ mirrored, the difference in $Delta P$ between the $P_"out"$-heavy and $P_"in"$-heavy member was computed. Only pairs with $|hat(alpha)| > 0.8$ are included to focus on configurations where the directional effect is most pronounced.

@fig-left-right-heavy-diff shows the average $Delta P$ difference ($P_"out"$-heavy minus $P_"in"$-heavy) per device for all qualifying mirror pairs. All three devices show a positive average difference, indicating that $P_"out"$\-dominant configurations consistently draw more power than their $P_"in"$-dominant counterparts at equivalent @dsp utilisation. The per-device averages are 0.277 W (Arria1, $n=17$), 0.342 W (Arria2, $n=19$), and 0.219 W (Arria3, $n=10$), yielding an overall average of 0.291 W across all qualifying pairs. This trend scales with $|hat(alpha)|$, with lower asymmetry factors producing less difference between pairs.

#figure(
  image("../Graphics/Results/lr assym/left-right-heavy-diff.png", width: 80%),
  caption: [Average power increase difference between $P_"out"$\-heavy and $P_"in"$\-heavy mirror configurations ($|hat(alpha)| > 0.8$) per Arria 10 device. All devices show a positive mean, with an overall average of 0.291 W (dashed line), indicating that output-channel-dominant configurations consistently draw more power than their input-channel-dominant counterparts at the same @dsp count.],
) <fig-left-right-heavy-diff>
\

The 0.291 W directional excess is consistent across devices and with the asymmetry in the overhead brackets visible in @tab-assym-overhead. The magnitude of the effect decreases as the asymmetry threshold is lowered toward zero, confirming that the directional difference is most pronounced at high asymmetry and converges near zero for balanced configurations. An equivalent mirror pair analysis on Agilex 7 devices shows the same direction of effect, with $P_"out"$\-heavy configurations averaging 0.56 W more than their $P_"in"$\-heavy counterparts, a larger absolute difference consistent with the greater overall $Delta P$ range on that platform.













== Spatial Parallelism Scaling <sec-spatial-par>

The spatial parallelism factor $P_"spatial"$ controls how many neighbouring pixels on a single input line are processed concurrently. Like the channel parallelism factors analysed in @sec-lr-asymmetry, $P_"spatial"$ multiplies directly into the total @dsp count. This section examines how varying $P_"spatial"$ affects $Delta P$ when the channel pair $(P_"in", P_"out")$ is held fixed, and how the rate of that effect depends on the size of the channel pair.

=== Linear Scaling with Spatial Parallelism

To isolate the effect of $P_"spatial"$, the analysis groups all baseline configurations by their $(P_"in", P_"out")$ pair, and device. Within each group, $Delta P$ is regressed against $P_"spatial"$ using a linear model. Only groups with at least three distinct $P_"spatial"$ values are included, yielding 46 valid pairs across Arria 10 devices. For each pair, the slope (W per unit increase in $P_"spatial"$) and the Pearson $R^2$ of the fit are recorded.

@fig-spatial-example shows a representative example for the pair $(P_"in" = 2, P_"out" = 6)$ on Arria 1. $Delta P$ increases from 0.72 W at $P_"spatial" = 2$ to 1.90 W at $P_"spatial" = 14$, a change of 166.8%, with a near-perfect linear fit. This monotonically increasing $Delta P$ pattern holds across all 46 valid pairs.

#figure(
  image("../Graphics/Results/spatial/spatial_scaling_example.png", width: 88%),
  caption: [Example of spatial parallelism scaling for the channel pair $(P_"in" = 2, P_"out" = 6)$ on Arria 1. $Delta P$ increases linearly with $P_"spatial"$ across the three measured values, with a near-perfect linear fit. The 166.8% increase from minimum to maximum $P_"spatial"$ illustrates the substantial power impact of spatial parallelism at this channel configuration.],
) <fig-spatial-example>
\

@fig-spatial-residuals shows the $R^2$ value for every valid pair plotted against its $P_"in" times P_"out"$ count. The mean $R^2$ across all 46 pairs is 0.993, with 37 of 46 pairs at or above 0.99. The eight pairs in the range $[0.97, 0.99)$ and the single outlier at $R^2 = 0.896$ are all concentrated at small $P_"in" times P_"out"$ values (below approximately 15). At these small channel-parallelism products, the absolute $Delta P$ values are low and the fixed measurement noise constitutes a larger fraction of the signal, reducing the apparent fit quality. For all pairs with $P_"in" times P_"out" > 15$, $R^2$ is at or above 0.985 on both devices.

#figure(
  image("../Graphics/Results/spatial/spatial_residuals.png", width: 92%),
  caption: [$R^2$ of the linear fit of $Delta P$ versus $P_"spatial"$ for each valid $(P_"in", P_"out")$ pair, plotted against the channel-parallelism product $P_"in" times P_"out"$. The mean $R^2 = 0.993$ is indicated in the title. The few lower values are concentrated at small $P_"in" times P_"out"$, consistent with measurement noise dominating at low absolute $Delta P$.],
) <fig-spatial-residuals>
\

On Agilex 7, 28 valid pairs are identified using the same three-measurement criterion. @fig-spatial-residuals-agilex shows the corresponding $R^2$ distribution. The mean $R^2$ across all 28 pairs is 0.864, lower than the Arria mean but still indicating predominantly strong linear fits. The pattern of degraded fit quality is concentrated at small $P_"in" times P_"out"$ values (below approximately 40), mirroring the Arria result.

#figure(
  image("../Graphics/Results/spatial/spatial_residuals_agilex.png", width: 92%),
  caption: [$R^2$ of the linear fit of $Delta P$ versus $P_"spatial"$ for each valid $(P_"in", P_"out")$ pair on Agilex 7, plotted against the channel-parallelism product $P_"in" times P_"out"$. The mean $R^2 = 0.864$ is lower than the Arria average, with degraded fits concentrated at small $P_"in" times P_"out"$ values, consistent with the noise floor effect seen on Arria.],
) <fig-spatial-residuals-agilex>
\

=== Slope Dependence on Channel Parallelism

While the scaling of $Delta P$ with $P_"spatial"$ is linear within every channel pair, the slope of that linear relationship, which indicates the power cost per unit of $P_"spatial"$, varies substantially across pairs. Slopes range from 0.033 W per spatial step for $(P_"in" = 3, P_"out" = 2)$ to 0.852 W per spatial step for $(P_"in" = 2, P_"out" = 28)$, a factor of approximately 26$times$ across the measured pairs. This variation is systematic: pairs with a larger channel-parallelism product $P_"in" times P_"out"$ consistently exhibit steeper slopes.

@fig-spatial-dsp shows the per-pair slope plotted against $P_"in" times P_"out"$ for all 46 valid pairs on Arria 10. The relationship is well described by a quadratic fit:

$
s(x) = 1.37 times 10^(-4) x^2 + 8.06 times 10^(-3) x - 1.98 times 10^(-2)
$

where $x = P_"in" times P_"out"$ and $s$ is the slope in W per spatial step. The fit achieves $R^2 = 0.988$ across all 46 pairs. The quadratic form implies that the marginal power cost of adding one unit of $P_"spatial"$ increases with the channel-parallelism product: the local slope of $s(x)$ rises from approximately 9.7 mW per $P_"in" times P_"out"$ unit at $x = 6$ to 23.4 mW at $x = 56$, the limits of the measured domain. Across the full domain, increasing $P_"in" times P_"out"$ from its minimum to its maximum corresponds to a rise in spatial slope of approximately 0.83 W per spatial step.

#figure(
  image("../Graphics/Results/spatial/spatial_dsp.png", width: 92%),
  caption: [Per-pair slope of $Delta P$ versus $P_"spatial"$ plotted against the channel-parallelism product $P_"in" times P_"out"$, for all 46 valid pairs on Arria 1 and Arria 3. The dashed curve shows the quadratic fit ($R^2 = 0.988$). Both devices follow the same trend, indicating that the slope dependence is a property of the channel-parallelism product rather than a device-specific effect.],
) <fig-spatial-dsp>
\

The two Arria devices producing valid pairs in @fig-spatial-dsp follow the same quadratic trend without systematic offset, confirming that the relationship is a property of the channel-parallelism product rather than a device-specific effect.

High $P_"spatial"$ values also tend to co-occur with small channel-parallelism pairs in the measured dataset: the average $P_"in" times P_"out"$ product decreases from 174 at $P_"spatial" = 1$ to 16 at $P_"spatial" = 14$.

On Agilex 7, the same analysis across 28 valid pairs yields a quadratic fit:

$
s(x) = 6.28 times 10^(-6) x^2 + 4.59 times 10^(-3) x - 5.17 times 10^(-3)
$

with $R^2 = 0.900$ across the measured domain $x in [1, 303]$. The positive quadratic relationship between slope and $P_"in" times P_"out"$ is confirmed on both platforms: a larger channel-parallelism product consistently increases the per-unit power cost of $P_"spatial"$. However, the curvature on Agilex is substantially smaller as the quadratic coefficient ($6.28 times 10^(-6)$) is more than an order of magnitude below the Arria value ($1.37 times 10^(-4)$), making the Agilex relationship nearly linear over its domain. The measured domain on Agilex also extends considerably further, up to $x = 303$ versus $x = 56$ on Arria.

















== Special Operating Modes <sec-opmodes>

Two alternative operating modes were evaluated on a subset of Arria 10 baseline configurations: @dsp *multipumping* and *center masking*. As described in @sec-measurement-procedure, each mode is applied to the same set of layer geometries and parallelism factors as the baseline, so that any difference in energy efficiency is attributable solely to the change in operating mode rather than to a change in hardware resource allocation. The two modes represent opposite modifications to the convolution's execution: multipumping increases @dsp troughput by running blocks at twice the device clock frequency, whereas skipcenter reduces the arithmetic workload by omitting the multiply-accumulate operation for the center pixel of each 3$times$3 kernel. As outlined in @sec-fpga-dsp, the present implementation halves the number of @dsp blocks with multipumping enabled, keeping the expected troughput the same as for the baseline configuration. Since all operating modes directly measure the effect of changes in @dsp usage, all tests including the baseline were conducted in inference only mode, which removes the unaffected parameter update phase from the results. Both evaluations use the same binning and filtering as the general results: per-device means are computed within 50-DSP-wide bins, and results are compared against the matched baseline bins.

=== Center masking

The center-masked convolution mode omits the center-pixel multiply-accumulate in each 3$times$3 convolution kernel, reducing required @dsp operations and the associated memory access by one ninth at fixed parallelism. 

@fig-avg-bin-energy-skipcenter shows the per-bin comparison of $E_"frame"$ between the baseline and center maskied configurations. Center masking reduces energy consumpterion by an average of 27.94% across the full @dsp range, with more pronounced absolute savings at lower @dsp counts. Measured $Delta P$ remains the same between baseline and center masking runs as the latter achieves higher troughput at fixed @dsp count.



#figure(
  image("../Graphics/Results/Special opmodes/fig-avg-bin-energy-skipcenter.pdf", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and centerm masked configurations on Arria 10, binned by theoretical @dsp count. Skipcenter reduces power draw in every bin; the absolute gap widens with @dsp count while the percentage reduction stabilises above @dsp $approx$ 100.],
) <fig-avg-bin-energy-skipcenter> 
\
- 0.753% average increase in energy consumption copared to baseline with skipcenter

=== Multipumping

@dsp multipumping assigns each @dsp block to a dedicated clock domain running at $2 times f_"clk"$, doubling the effective compute throughput per @dsp block without changing the number of instantiated blocks. In the @nada framework, multipumping is used to halve the required @dsp count at equivalent throughput: a layer requiring $N$ @dsp blocks in baseline mode requires only $N\/2$ with multipumping enabled @KKS24. In this measurement setup, the number of processed frames was held constant and the @dsp allocation was unchanged, so the experiment does not report throughput scaling; it isolates the power overhead of enabling multipumping at fixed workload and fixed configured @dsp count.

@fig-avg-bin-energy-mp shows per bin $E_"frame"$ comparison between baseline and multipumped configurations. Especially in more stable high-@dsp regimes no measurable difference in energy efficiency. At lower @dsp use, some efficiency improvements compard to baseline, but this is likely a noise-floor effect as the absolute $Delta P$ values are lowesr in this region. Between baseline and multipumped tests, $Delta P$ is consitently $approx 26.2%$ higher for multipumped configurations, with no clear trend across the @dsp range.

#figure(
  image("../Graphics/Results/Special opmodes/fig-avg-bin-energy-mp.pdf", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and multipumped configurations on Arria 10. Multipumping increases power draw in every bin; the absolute gap grows with @dsp count while the percentage overhead stabilises above @dsp $approx$ 100.],
) <fig-avg-bin-energy-mp>
\

- 25.470% average increase in energy consmption copared to baseline with mp


