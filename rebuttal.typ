We thank the reviewers and address recurring concerns first.

1. What decision changes (A1, B, C)
  Network-level GOPS/W aggregates over the per-layer mapping choices that set energy. A planner distributing a fixed DSP budget chooses, per layer, ($Pi_"in"$, $Pi_"out"$, $Pi_"spatial"$) and whether to multipump; our data changes two of these choices. At |alpha| > 0.8 the output-dominant member of a mirror pair -- identical DSP count and throughput -- costs 5.9% (Arria) / 4.8% (Agilex) more per frame, favoring the input-dominant mirror at zero resource cost. Multipumping, often treated as free DSP recovery, costs +25.4% per frame. Neither is visible in a network-level GOPS/W figure. The parallelism-throughput-idle relationship is indeed expected; our contribution is measuring its per-layer magnitude, not discovering it.

2. "Energy-neutral" is a result, not a failure (A)
  We report the flat landscape deliberately: $Pi_"spatial"$ and f_clk are energy-neutral within measurement resolution and can be set purely for throughput, leaving DSP utilization plus the two effects above as the real energy decisions. Establishing flatness at few-percent resolution requires this precision.

3. Measurement vs. HLS/vendor estimation (A2, B, C)
  This comparison is Fig. 2; we did not draw it sharply enough. Simulated total power tracks measurement ($R^2 = 0.79$) with a systematic board-level offset and 5% residual spread; the simulated power delta deviates by -23% on average, with a 26% configuration-to-configuration spread (5th-95th percentile: -73% to +14%). The 5-6% and 25% effects lie inside that error band: vendor estimation suffices for coarse exploration but cannot resolve them.

4. Power isolation (C)
  Delta P = P_active - P_idle uses a single bitstream: the DUT is instantiated and clocked in both phases, only the on-device RNG stream and start trigger differ, so static power, regulators, PCIe, and control logic cancel. Residual uncertainty is bounded by the repeatability campaign: below 0.4% across three boards with full re-synthesis.

5. MobileNetV2 decomposition (B)
  From Table I, energy/frame = (P_idle + Delta P)/throughput. Of the 3.4% reduction, ~0.4 points come from lower differential energy (32.0 to 31.5 mJ) and ~3.0 points from amortizing 149.7 W idle power over 4.0% higher throughput. Both follow from the energy-aware ranking; the gain is throughput-mediated, as our idle-dominance argument predicts, and we claim no direct compute-energy saving.

6. Figure 1 and toolchain (B)
  Each configuration produces its own bitstream; the parallel streams depict batch scheduling only. We will collapse the figure to configuration->synthesis->bitstream->measurement and add toolchain details (Quartus Prime Pro TODO-version, per-f_test timing constraints, mean synthesis runtime TODO min, CI-scheduled jobs).

7. Remaining points
  CPF (D) is the analytic bottleneck of forward, backward, and I/O line-buffer cycles; the predicted frame count over a 240 s run deviates from measurement by under 0.05%. Transformers (D): layers implement a common interface; extension adds layer logic without altering the measurement path. $Pi_"in"$/$Pi_"out"$ (C) will be introduced more prominently. Citation artifacts will be corrected. Release (A): the flow orchestrates site-specific infrastructure (CI-run Quartus builds, board farm, PMBus power capture); we will release the separable components: hardware generation, measurement client, analysis scripts.
