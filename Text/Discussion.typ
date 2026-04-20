= Discussion <sec-discussion>

This chapter interprets the results presented in @sec-results in the context of the NADA framework's design goals, discusses the significance of the key findings, and identifies limitations of the current work together with directions for future research.

== Measurement quality and repeatability

Run-to-run power delta variation on Arria 10 averaged 0.019 W across repeated configurations, well within measurement jitter, confirming that the synthesis-to-measurement pipeline introduces no systematic drift. On Agilex 7, run-to-run repeatability was not directly measured, but the consistency of $Delta P$ trends across both devices provides indirect evidence of stability. A 10% synthesis failure rate on Agilex 7 (vs 1% on Arria 10) reflects the greater routing complexity of the larger fabric and is an operational factor to account for in large-scale automated measurement campaigns; the framework's batched-job design handles this gracefully by skipping failed jobs without interrupting the campaign.

== DSP count as primary power predictor

$Delta P$ scales broadly with synthesised DSP count on both platforms, consistent with the expectation that dynamic power grows with the number of active switching blocks. This validates the use of DSP count as the primary independent variable and confirms that the framework captures the dominant power driver across a wide configuration space @ZLS15. However, substantial within-bracket spread at equivalent DSP counts shows that DSP count alone is insufficient to predict power, motivating the three-parameter decomposition into $P_"in"$, $P_"out"$, and $P_"spatial"$. The scale difference between platforms (peak $Delta P$ reaching 43% of idle on Arria 10 and 117% on Agilex 7) reflects the wider parallelism budgets accessible on the larger device: on Arria, static power dominates; on Agilex, the dynamic contribution from computation becomes the primary power component at high utilisation.

== Effect of channel parallelism asymmetry

Balanced channel splits are the most power-efficient at a given DSP count, with average overhead of 0.37-0.40 W above the group minimum in the central asymmetry brackets. Overhead increases monotonically toward extreme splits, reaching 3.56 W for extreme $P_"in"$-heavy and 2.10 W for extreme $P_"out"$-heavy configurations. The directional asymmetry, where $P_"out"$-heavy configurations consistently draw more power than their $P_"in"$-heavy mirrors, holds across all three Arria 10 devices and on Agilex 7, with a mean directional bias of 0.291 W on Arria and 0.56 W on Agilex. In weight-stationary dataflow @CKES17, a larger $P_"out"$ increases the number of simultaneous output accumulation paths and their associated register activity; a larger $P_"in"$ widens the input broadcast bus without proportionally increasing stateful accumulation, resulting in lower overhead per unit of asymmetry. The CP-SAT planner's throughput objective does not penalise imbalance @KKS24; adding a light asymmetry penalty to the objective could therefore recover 5-14% of $Delta P$ at no throughput cost.

== Spatial parallelism scaling

Within every fixed channel pair, $Delta P$ is linear in $P_"spatial"$ with near-universally high $R^2$ (mean 0.993 across 46 Arria pairs; 0.864 across 28 Agilex pairs), confirming that $P_"spatial"$ acts multiplicatively, consistent with the structural replication model, where each additional spatial unit instantiates a complete independent kernel replica @KKS24. The per-pair slope itself scales quadratically with $P_"in" times P_"out"$ on Arria ($R^2 = 0.988$) and nearly linearly on Agilex ($R^2 = 0.900$), meaning the three parameters interact: power cannot be predicted from $P_"spatial"$ alone without knowing the channel pair. The substantially lower curvature on Agilex ($6.28 times 10^(-6)$ vs $1.37 times 10^(-4)$) suggests that the Agilex DSP and routing architecture distributes spatial fan-out more efficiently at large channel products, though the much wider domain on Agilex ($P_"in" times P_"out"$ up to 303 vs 56) may also dilute any quadratic term into an effectively linear regime over the measured range.

== Special operating modes

Skipcenter reduces average $Delta P$ by 2.167 W (58%), substantially exceeding the $1\/9$ ($approx$11%) arithmetic saving from omitting the center pixel of a 3$times$3 kernel. The amplified saving arises because weight-stationary execution @CKES17 compounds the center-pixel omission across register loads, M20K accesses, and accumulation chain activity, all of which are eliminated together. Multipumping increases average $Delta P$ by 0.720 W (20%), far below the factor-of-two overhead that doubling the DSP clock frequency alone would imply. The modest overhead reflects that only the DSP clock domain operates at $2 times f_"clk"$; routing, clock tree, and on-chip memory power are unaffected @SKH02, placing the DSP switching contribution at roughly 20% of total $Delta P$ at baseline parallelism levels. The two modes are not symmetric trade-offs: skipcenter's saving is three times larger in absolute terms, but it modifies the mathematical output of the convolution and is only valid where center-pixel omission is semantically acceptable; multipumping is correctness-preserving with a bounded and predictable power cost.

== Limitations

The current measurements have several limitations in scope. All configurations use $3 times 3$ kernels and $14 times 14$ spatial resolution; whether the observed DSP-linear and spatial-multiplicative trends hold for other kernel sizes or spatial dimensions is not validated. Operating mode experiments (skipcenter, multipumping) were conducted on Arria 10 only, leaving Agilex 7 behaviour under those modes unmeasured. DSP overhead validation was similarly limited to Arria 10, as differences in Quartus primitive reporting prevented equivalent resource accounting on Agilex. Configurations using higher channel counts and inference-only mode were also evaluated, but these confound three factors simultaneously (channel count, operating mode, and $P_"spatial"$ restriction), preventing attribution of the observed excess $Delta P$ to any single cause; those results are therefore not included in the main analysis. Finally, the framework reports steady-state average power; for latency-constrained deployments, energy per inference would be the more relevant metric and requires a different measurement approach.

== Future work

Several extensions follow directly from these findings.

- *Generalise geometry coverage.* Validate the DSP-linear and spatial-multiplicative trends across additional kernel sizes ($1 times 1$, $5 times 5$) and larger spatial resolutions to establish how broadly the current results generalise beyond the $3 times 3$, $14 times 14$ anchor configuration.

- *Agilex operating mode experiments.* Run skipcenter and multipumping measurements on Agilex 7 to determine whether the mode impact and the ~20% DSP power fraction implied by multipumping scale similarly on the larger platform.

- *Isolate high-channel-count effects.* Design a controlled experiment that varies channel count, operating mode, and $P_"spatial"$ restriction independently, allowing the individual power contributions that were confounded in the current high-channel-count configurations to be separated.

- *Lightweight power prediction model.* Use the measured asymmetry overhead and spatial slope relationships as training data for a regression-based power model (e.g. quadratic in $P_"in"$, $P_"out"$, $P_"spatial"$), enabling fast parameter-space search without requiring full synthesis for each candidate.

- *Asymmetry penalty in the CP-SAT planner.* Incorporate a weighted asymmetry penalty into the planner objective @KKS24 and measure the resulting $Delta P$ reduction at equivalent throughput to directly quantify the practical value of the asymmetry finding for automated deployment planning.
