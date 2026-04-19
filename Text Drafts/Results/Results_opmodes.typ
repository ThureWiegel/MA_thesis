== Special Operating Modes <sec-opmodes>

Two alternative operating modes were evaluated on a subset of the Arria 10 baseline configurations: @dsp *multipumping* and *center-skipping*. As described in @methodology, each mode is applied to the same set of layer geometries and parallelism factors as the baseline, so that any difference in $Delta P$ is attributable solely to the change in operating mode rather than to a change in hardware resource allocation. The two modes represent opposite modifications to the convolution's execution: multipumping increases the effective throughput of each @dsp block by running it at twice the device clock frequency, whereas center-skipping reduces the arithmetic workload by omitting the multiply-accumulate operation for the center pixel of each 3$times$3 kernel. Both evaluations use the same binning and filtering as the general results: per-device means are computed within 50-DSP-wide bins, and results are compared against the matched baseline bins.

=== Center-Skipping

The center-skipping mode omits the center-pixel multiply-accumulate in each 3$times$3 convolution kernel, reducing active @dsp operations by one ninth at fixed parallelism.

@fig-avg-bin-dsp-skipcenter shows the per-bin comparison of $Delta P$ between the baseline and skipcenter configurations. Skipcenter consistently reduces $Delta P$ across all 24 overlapping bins, with an average absolute reduction of 2.167 W ($-$58.2%). The two lowest bins show smaller reductions ($-$24.6% and $-$17.0%), consistent with the noise-floor effect at low absolute $Delta P$ seen throughout the results. Above @dsp $approx$ 100, both the absolute reduction and the percentage saving are broadly stable, with the percentage remaining in the range of $-$44% to $-$71% and showing no systematic trend across the @dsp range.

#figure(
  image("../../Graphics/Results/Special opmodes/fig-avg-bin-dsp-skipcenter.png", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and skipcenter configurations on Arria 10, binned by theoretical @dsp count. Skipcenter reduces power draw in every bin; the absolute gap widens with @dsp count while the percentage reduction stabilises above @dsp $approx$ 100.],
) <fig-avg-bin-dsp-skipcenter>

=== Multipumping

@dsp multipumping assigns each @dsp block to a dedicated clock domain running at $2 times f_"clk"$, doubling the effective compute throughput per @dsp block without changing the number of instantiated blocks. In this measurement setup, the number of processed frames was held constant, so the experiment does not report throughput scaling; it reports the power overhead of enabling multipumping at fixed workload.

@fig-avg-bin-dsp-mp shows the per-bin comparison between baseline and multipumped $Delta P$. Multipumping increases power draw across all 24 bins, with an average absolute overhead of 0.720 W (+20.1%). As with skipcenter, the lowest two bins diverge from the general trend (6.6% and 10.1% overhead at @dsp = 0 and 50 respectively), consistent with the noise-floor effect at low absolute $Delta P$. Above @dsp $approx$ 100, the percentage overhead is broadly stable in the range of 16-29% with no systematic trend. The @dsp = 250 bin is an outlier at 31.3%, but given the variability across neighbouring bins this is likely a sampling artefact. The ~20% average overhead is substantially below the factor-of-two increase in @dsp clock frequency that multipumping introduces.

#figure(
  image("../../Graphics/Results/Special opmodes/fig-avg-bin-dsp-mp.png", width: 92%),
  caption: [Per-bin comparison of mean $Delta P$ for baseline and multipumped configurations on Arria 10. Multipumping increases power draw in every bin; the absolute gap grows with @dsp count while the percentage overhead stabilises above @dsp $approx$ 100.],
) <fig-avg-bin-dsp-mp>

