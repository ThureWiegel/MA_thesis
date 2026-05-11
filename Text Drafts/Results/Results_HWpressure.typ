// == Hardware-Pressure Results <sec-hw-pressure>

// Hardware-pressure configurations were designed to push @dsp and memory utilisation toward device limits by increasing channel counts to $C_"in" = C_"out" = 280$ and enabling inference-only mode, as described in @sec-methodology. This contrasts with the baseline configuration ($C_"in" = C_"out" = 88$, full training mode), which uses moderate channel counts to maximise permutation coverage. To further concentrate @dsp resources in the channel parallelism dimensions, $Pi_"spatial"$ was restricted to values of 1 and 2 in the hardware-pressure set. This constraint prevents the @cp-sat planner from allocating @dsp budget toward spatial replication, directing it instead toward higher $Pi_"in"$ and $Pi_"out"$ factors and thereby maximising channel-level hardware pressure. To assess the effect of operating at high resource utilisation, hardware-pressure and baseline measurements are compared at equivalent synthesised @dsp counts using a 50-@dsp-wide binning scheme. Because the two sets differ in channel count, operating mode, and spatial parallelism range, the observed power differences reflect the combined effect of these factors and cannot be attributed to any single one in isolation.

// The increased channel count also substantially raises on-chip memory demand: the full weight tensor ($C_"in" times C_"out" times k_h times k_w$ values stored in @m20k) grows from approximately 0.27 MB at baseline to 2.69 MB at hardware-pressure, a factor of approximately $10 times$, at identical kernel geometry.

// @fig-avg-bin-dsp-hwpressure shows the average $Delta P$ per @dsp bin for hardware-pressure and baseline configurations across all overlapping bins. Both sets exhibit a broadly increasing $Delta P$ with @dsp count. Hardware-pressure configurations consistently show higher $Delta P$ at equivalent @dsp levels, with the gap widening at higher utilisation. Across all 18 overlapping bins, the mean excess is 0.840 W, corresponding to an average percentage increase of 31.5%. Two bins at @dsp = 0 and @dsp = 700 show negative differences; both fall within the measurement noise floor and are not considered representative.

// #figure(
//   image("../../Graphics/Results/HW pressure/fig-avg-bin-dsp-hwpressure.png", width: 92%),
//   caption: [Average $Delta P$ per 50-@dsp-wide bin for hardware-pressure ($n = 165$) and baseline ($n = 711$) configurations on Arria 10. Baseline measurements shown in blue, hardware-pressure in red.],
// ) <fig-avg-bin-dsp-hwpressure>

// @fig-pct-increase-hwpressure shows the per-bin percentage increase. At low @dsp counts (below approximately 200) the percentage increase shows high variance, consistent with proximity to the measurement noise floor. Above @dsp = 200 it stabilises, averaging approximately 34.6% across the 14 bins in that range.

// #figure(
//   image("../../Graphics/Results/HW pressure/percent_increase_hwpressure.png", width: 92%),
//   caption: [Per-bin percentage increase in $Delta P$ for hardware-pressure configurations relative to baseline on Arria 10. The dashed line marks zero. The trend stabilises at approximately 34.6% above @dsp = 200.],
// ) <fig-pct-increase-hwpressure>

// The consistent ~30% excess in $Delta P$ at matched @dsp counts shows that @dsp count alone does not fully characterise hardware load when channel counts and operating modes differ. The contributing factors and their relative roles are discussed in @sec-discussion.
