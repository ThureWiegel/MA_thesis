== Special Operating Modes <sec-opmodes>

Two alternative operating modes were evaluated on a subset of the Arria 10 baseline configurations: @dsp *multipumping* and *center-skipping*. As described in @methodology, each mode is applied to the same set of layer geometries and parallelism factors as the baseline, so that any difference in $Delta P$ is attributable solely to the change in operating mode rather than to a change in hardware resource allocation. The two modes represent opposite modifications to the convolution's execution: multipumping increases the effective throughput of each @dsp block by running it at twice the device clock frequency, whereas center-skipping reduces the arithmetic workload by omitting the multiply-accumulate operation for the center pixel of each 3$times$3 kernel. Both evaluations use the same binning and filtering as the general results: per-device means are computed within 50-DSP-wide bins, and results are compared against the matched baseline bins.

=== Center-Skipping

The center-skipping mode omits the center-pixel multiply-accumulate in each 3$times$3 convolution kernel, reducing active @dsp operations by one ninth at fixed parallelism.

@fig-avg-bin-dsp-skipcenter shows the per-bin comparison of $Delta P$ between the baseline and skipcenter configurations. Across all 24 overlapping bins, skipcenter consistently reduces $Delta P$, with an average absolute reduction of 2.167 W and an average percentage decrease of 58.2%.

#figure(
  image("../../Graphics/Results/Special opmodes/fig-avg-bin-dsp-skipcenter.png", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and skipcenter configurations on Arria 10, binned by theoretical @dsp count. Skipcenter reduces power draw in every bin. The absolute gap widens at higher @dsp utilisation, while the percentage reduction remains broadly consistent above @dsp $approx$ 100 (see @fig-pct-increase-skipcenter).],
) <fig-avg-bin-dsp-skipcenter>

@fig-pct-increase-skipcenter shows the per-bin percentage change relative to the baseline. The two lowest bins (@dsp = 0 and @dsp = 50) show notably smaller percentage reductions: $-$24.6% and $-$17.0% respectively, compared to a range of $-$44% to $-$71% for bins above @dsp = 200. This is consistent with the noise-floor effect observed throughout the results: at low parallelism, the absolute $Delta P$ is small and static power components which are unaffected by the operating mode constitute a larger fraction of the total measurement. Above @dsp = 200, the percentage reduction is broadly stable and shows no systematic trend across the range.

#figure(
  image("../../Graphics/Results/Special opmodes/percent_increase_skipcenter.png", width: 92%),
  caption: [Per-bin percentage change in $Delta P$ for skipcenter relative to baseline on Arria 10. Reductions at the two lowest bins are smaller due to noise-floor effects at low absolute $Delta P$.],
) <fig-pct-increase-skipcenter>

=== Multipumping

@dsp multipumping assigns each @dsp block to a dedicated clock domain running at $2 times f_"clk"$, doubling the effective compute throughput per @dsp block without changing the number of instantiated blocks. In this measurement setup, the number of processed frames was held constant, so the experiment does not report throughput scaling; it reports the power overhead of enabling multipumping at fixed workload.

@fig-avg-bin-dsp-mp shows the per-bin comparison between baseline and multipumped $Delta P$. Multipumping increases power draw across all 24 bins, with an average absolute overhead of 0.720 W and an average percentage increase of 20.1%.

#figure(
  image("../../Graphics/Results/Special opmodes/fig-avg-bin-dsp-mp.png", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and multipumped configurations on Arria 10. Multipumping increases power draw in every bin, with the absolute gap growing at higher @dsp utilisation.],
) <fig-avg-bin-dsp-mp>

@fig-pct-increase-mp shows the per-bin percentage overhead. The lowest two bins again diverge from the general trend: DSP = 0 shows only 6.6% and DSP = 50 shows 10.1% overhead, compared to a range of 16-29% across higher bins, consistent with the noise-floor effect seen throughout the results.

#figure(
  image("../../Graphics/Results/Special opmodes/percent_increase_mp.png", width: 92%),
  caption: [Per-bin percentage increase in $Delta P$ for multipumped configurations relative to baseline on Arria 10. The overhead at the two lowest bins is smaller due to noise-floor effects.],
) <fig-pct-increase-mp>

Above DSP = 100, the percentage overhead is broadly stable in the range of 16-29%, with no systematic trend across the @dsp range. The DSP = 250 bin is an outlier at 31.3%, but given the variability across neighbouring bins this is likely a sampling artefact rather than a structural effect. Notably, the ~20% average overhead is substantially below the factor-of-two increase in @dsp clock frequency that multipumping introduces.

