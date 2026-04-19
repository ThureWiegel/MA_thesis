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

@fig-norm-assym-overmin-average shows the average power overhead per 0.2-wide $hat(alpha)$ bracket, pooled across all three Arria 10 devices. The distribution exhibits a clear U-shape: overhead is lowest for near-balanced configurations and rises at both extremes. In the central brackets ($hat(alpha) in [-0.2, 0.2)$), average overhead is around 0.37-0.40 W, indicating that balanced channel splits operate close to the minimum power configuration for their @dsp group. At the extreme brackets, overhead increases substantially: configurations in $hat(alpha) in [-1.0, -0.8)$ show an average overhead of 3.56 W, while those in $hat(alpha) in [0.8, 1.0)$ show 2.10 W.
#figure(
  image("../../Graphics/Results/lr assym/norm-assym-overmin-average.png", width: 88%),
  caption: [Average power overhead per 0.2-wide weighted asymmetry bracket, pooled across all three Arria 10 devices. The U-shape indicates that balanced configurations ($hat(alpha) approx 0$) are closest to optimal at their @dsp level, while extreme asymmetries in either direction carry increasing overhead. Left-heavy extremes ($hat(alpha) approx -1$) peak higher than right-heavy extremes ($hat(alpha) approx 1$).],
) <fig-norm-assym-overmin-average>

#figure(
  table(
    columns: 3,
    align: (center, center, center),
    table.header(
      [*$hat(alpha)$ bracket*],
      [*Avg. watt over min (W)*],
      [*n*],
    ),
    [$[-1.0, -0.8)$], [3.561718],  [7],
    [$[-0.8, -0.6)$], [1.602699],  [9],
    [$[-0.6, -0.4)$], [1.048829],  [34],
    [$[-0.4, -0.2)$], [0.724408],  [68],
    [$[-0.2, -0.0)$], [0.370877],  [220],
    [$[-0.0,  0.2)$], [0.395785],  [255],
    [$[ 0.2,  0.4)$], [0.875439],  [66],
    [$[ 0.4,  0.6)$], [1.057442],  [36],
    [$[ 0.6,  0.8)$], [1.138607],  [11],
    [$[ 0.8,  1.0)$], [2.103589],  [5],
  ),
  caption: [Average power overhead and sample count per weighted asymmetry bracket across all Arria baseline configurations.],
) <tab-assym-overhead>

The sample distribution in @tab-assym-overhead itself reflects the structure of the parallelism space: the two central brackets contain 475 of the 711 valid configurations, while the four extreme brackets ($|hat(alpha)| > 0.6$) together contain only 32. This concentration near balanced splits arises from the divisor structure of the channel counts: moderate $P_"in"$ and $P_"out"$ values are more numerous, whereas extreme splits require one factor to be very small relative to the other, which is only achievable for a small number of divisor combinations. Therefore the extreme-bracket averages are based on fewer samples.

@fig-norm-assym-overmin shows the per-configuration power overhead values and per-device smoothed trend lines. The U-shape is visible in the trend lines for all three devices, with Arria 2 consistently showing higher absolute overhead than Arria 1 and Arria 3 throughout the range. This device-level offset reflects the difference in configuration sets allocated to each device rather than a hardware-specific effect, as the trend shape is consistent across all three.

#figure(
  image("../../Graphics/Results/lr assym/norm-assym-overmin.png", width: 92%),
  caption: [Power overhead versus weighted asymmetry factor $hat(alpha)$ for all valid Arria 10 baseline configurations. Individual points are shown with transparency; solid lines show per-device smoothed trends.],
) <fig-norm-assym-overmin>

=== Directional Asymmetry: Output-Channel Dominance

To quantify further differences between P_"in"$ and $P_"out"$ heavy configurations, a mirror pair analysis was performed: for each pair of configurations sharing the same @dsp count, spatial parallelism factor, and device, but with $P_"in"$ and $P_"out"$ mirrored, the difference in $Delta P$ between the $P_"out"$-heavy and $P_"in"$-heavy member was computed. Only pairs with $|hat(alpha)| > 0.8$ are included to focus on configurations where the directional effect is most pronounced.

@fig-left-right-heavy-diff shows the average $Delta P$ difference ($P_"out"$-heavy minus $P_"in"$-heavy) per device for all qualifying mirror pairs. All three devices show a positive average difference, indicating that $P_"out"$\-dominant configurations consistently draw more power than their $P_"in"$-dominant counterparts at equivalent @dsp utilisation. The per-device averages are 0.277 W (Arria1, $n=17$), 0.342 W (Arria2, $n=19$), and 0.219 W (Arria3, $n=10$), yielding an overall average of 0.291 W across all qualifying pairs. This trend scales with $|hat(alpha)|$, with lower assymetry factors producing less difference between pairs.

#figure(
  image("../../Graphics/Results/lr assym/left-right-heavy-diff.png", width: 80%),
  caption: [Average power increase difference between $P_"out"$\-heavy and $P_"in"$\-heavy mirror configurations ($|hat(alpha)| > 0.8$) per Arria 10 device. All devices show a positive mean, with an overall average of 0.291 W (dashed line), indicating that output-channel-dominant configurations consistently draw more power than their input-channel-dominant counterparts at the same @dsp count.],
) <fig-left-right-heavy-diff>

The 0.291 W directional excess is consistent across devices and with the asymmetry in the overhead brackets visible in @tab-assym-overhead. The magnitude of the effect decreases as the asymmetry threshold is lowered toward zero, confirming that the directional difference is most pronounced at high asymmetry and converges near zero for balanced configurations. An equivalent mirror pair analysis on Agilex 7 devices shows the same direction of effect, with $P_"out"$\-heavy configurations averaging 0.56 W more than their $P_"in"$\-heavy counterparts, a larger absolute difference consistent with the greater overall $Delta P$ range on that platform.
