== Spatial Parallelism Scaling <sec-spatial-par>

The spatial parallelism factor $Pi_"spatial"$ controls how many neighbouring pixels on a single input line are processed concurrently. Like the channel parallelism factors analysed in @sec-lr-asymmetry, $Pi_"spatial"$ multiplies directly into the total @dsp count. This section examines how varying $Pi_"spatial"$ affects $Delta P$ when the channel pair $(Pi_"in", Pi_"out")$ is held fixed, and how the rate of that effect depends on the size of the channel pair.

=== Linear Scaling with Spatial Parallelism

To isolate the effect of $Pi_"spatial"$, the analysis groups all baseline configurations by their $(Pi_"in", Pi_"out")$ pair, and device. Within each group, $Delta P$ is regressed against $Pi_"spatial"$ using a linear model. Only groups with at least three distinct $Pi_"spatial"$ values are included, yielding 46 valid pairs across Arria 10 devices. For each pair, the slope (W per unit increase in $Pi_"spatial"$) and the Pearson $R^2$ of the fit are recorded.

@fig-spatial-example shows a representative example for the pair $(Pi_"in" = 2, Pi_"out" = 6)$ on Arria 1. $Delta P$ increases from 0.72 W at $Pi_"spatial" = 2$ to 1.90 W at $Pi_"spatial" = 14$, a change of 166.8%, with a near-perfect linear fit. This monotonically increasing $Delta P$ pattern holds across all 46 valid pairs.

#figure(
  image("../../Graphics/Results/spatial/spatial_scaling_example.png", width: 88%),
  caption: [Example of spatial parallelism scaling for the channel pair $(Pi_"in" = 2, Pi_"out" = 6)$ on Arria 1. $Delta P$ increases linearly with $Pi_"spatial"$ across the three measured values, with a near-perfect linear fit. The 166.8% increase from minimum to maximum $Pi_"spatial"$ illustrates the substantial power impact of spatial parallelism at this channel configuration.],
) <fig-spatial-example>
\
@fig-spatial-residuals shows the $R^2$ value for every valid pair plotted against its $Pi_"in" times Pi_"out"$ count. The mean $R^2$ across all 46 pairs is 0.993, with 37 of 46 pairs at or above 0.99. The eight pairs in the range $[0.97, 0.99)$ and the single outlier at $R^2 = 0.896$ are all concentrated at small $Pi_"in" times Pi_"out"$ values (below approximately 15). At these small channel-parallelism products, the absolute $Delta P$ values are low and the fixed measurement noise constitutes a larger fraction of the signal, reducing the apparent fit quality. For all pairs with $Pi_"in" times Pi_"out" > 15$, $R^2$ is at or above 0.985 on both devices.

#figure(
  image("../../Graphics/Results/spatial/spatial_residuals.png", width: 92%),
  caption: [$R^2$ of the linear fit of $Delta P$ versus $Pi_"spatial"$ for each valid $(Pi_"in", Pi_"out")$ pair, plotted against the channel-parallelism product $Pi_"in" times Pi_"out"$. The mean $R^2 = 0.993$ is indicated in the title. The few lower values are concentrated at small $Pi_"in" times Pi_"out"$, consistent with measurement noise dominating at low absolute $Delta P$.],
) <fig-spatial-residuals>
\
On Agilex 7, 28 valid pairs are identified using the same three-measurement criterion. @fig-spatial-residuals-agilex shows the corresponding $R^2$ distribution. The mean $R^2$ across all 28 pairs is 0.864, lower than the Arria mean but still indicating predominantly strong linear fits. The pattern of degraded fit quality is concentrated at small $Pi_"in" times Pi_"out"$ values (below approximately 40), mirroring the Arria result.

#figure(
  image("../../Graphics/Results/spatial/spatial_residuals_agilex.png", width: 92%),
  caption: [$R^2$ of the linear fit of $Delta P$ versus $Pi_"spatial"$ for each valid $(Pi_"in", Pi_"out")$ pair on Agilex 7, plotted against the channel-parallelism product $Pi_"in" times Pi_"out"$. The mean $R^2 = 0.864$ is lower than the Arria average, with degraded fits concentrated at small $Pi_"in" times Pi_"out"$ values, consistent with the noise floor effect seen on Arria.],
) <fig-spatial-residuals-agilex>
\
=== Slope Dependence on Channel Parallelism

While the scaling of $Delta P$ with $Pi_"spatial"$ is linear within every channel pair, the slope of that linear relationship, which indicates the power cost per unit of $Pi_"spatial"$, varies substantially across pairs. Slopes range from 0.033 W per spatial step for $(Pi_"in" = 3, Pi_"out" = 2)$ to 0.852 W per spatial step for $(Pi_"in" = 2, Pi_"out" = 28)$, a factor of approximately 26$times$ across the measured pairs. This variation is systematic: pairs with a larger channel-parallelism product $Pi_"in" times Pi_"out"$ consistently exhibit steeper slopes.

@fig-spatial-dsp shows the per-pair slope plotted against $Pi_"in" times Pi_"out"$ for all 46 valid pairs on Arria 10. The relationship is well described by a quadratic fit:

$
s(x) = 1.37 times 10^(-4) x^2 + 8.06 times 10^(-3) x - 1.98 times 10^(-2)
$

where $x = Pi_"in" times Pi_"out"$ and $s$ is the slope in W per spatial step. The fit achieves $R^2 = 0.988$ across all 46 pairs. The quadratic form implies that the marginal power cost of adding one unit of $Pi_"spatial"$ increases with the channel-parallelism product: the local slope of $s(x)$ rises from approximately 9.7 mW per $Pi_"in" times Pi_"out"$ unit at $x = 6$ to 23.4 mW at $x = 56$, the limits of the measured domain. Across the full domain, increasing $Pi_"in" times Pi_"out"$ from its minimum to its maximum corresponds to a rise in spatial slope of approximately 0.83 W per spatial step.

#figure(
  image("../../Graphics/Results/spatial/spatial_dsp.png", width: 92%),
  caption: [Per-pair slope of $Delta P$ versus $Pi_"spatial"$ plotted against the channel-parallelism product $Pi_"in" times Pi_"out"$, for all 46 valid pairs on Arria 1 and Arria 3. The dashed curve shows the quadratic fit ($R^2 = 0.988$). Both devices follow the same trend, indicating that the slope dependence is a property of the channel-parallelism product rather than a device-specific effect.],
) <fig-spatial-dsp>
\
The two Arria devices producing valid pairs in @fig-spatial-dsp follow the same quadratic trend without systematic offset, confirming that the relationship is a property of the channel-parallelism product rather than a device-specific effect.

High $Pi_"spatial"$ values also tend to co-occur with small channel-parallelism pairs in the measured dataset: the average $Pi_"in" times Pi_"out"$ product decreases from 174 at $Pi_"spatial" = 1$ to 16 at $Pi_"spatial" = 14$.

On Agilex 7, the same analysis across 28 valid pairs yields a quadratic fit:

$
s(x) = 6.28 times 10^(-6) x^2 + 4.59 times 10^(-3) x - 5.17 times 10^(-3)
$

with $R^2 = 0.900$ across the measured domain $x in [1, 303]$. The positive quadratic relationship between slope and $Pi_"in" times Pi_"out"$ is confirmed on both platforms: a larger channel-parallelism product consistently increases the per-unit power cost of $Pi_"spatial"$. However, the curvature on Agilex is substantially smaller as the quadratic coefficient ($6.28 times 10^(-6)$) is more than an order of magnitude below the Arria value ($1.37 times 10^(-4)$), making the Agilex relationship nearly linear over its domain. The measured domain on Agilex also extends considerably further, up to $x = 303$ versus $x = 56$ on Arria.
