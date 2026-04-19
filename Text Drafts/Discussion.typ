= Discussion <sec-discussion>

// ============================================================
// SECTION 1 — WHAT TO COVER AND HOW (discussion structure)
//
// Remember: this thesis is primarily about the framework.
// The measurements validate and demonstrate it — they are not
// the primary contribution. Keep physical interpretation brief
// (1 short paragraph per finding). The heavier intellectual
// work is framework validation, limitations, and future scope.
// ============================================================

// --- FINDING 1: Framework validity and measurement quality ---
// WHAT: The framework produces repeatable, high-quality measurements
//   at scale across two device families.
// HOW TO COVER:
//   - Lead with the repeatability result: mean 0.019 W run-to-run
//     difference on Arria is within measurement jitter, confirming
//     that the full synthesis-to-measurement pipeline introduces no
//     systematic drift
//   - Note that Agilex repeatability was not directly measured but
//     internal consistency of ΔP trends across both Agilex devices
//     provides indirect evidence of stability
//   - Acknowledge the Agilex synthesis failure rate (10%) as an
//     operational limitation: automated campaigns on larger fabrics
//     will require handling of synthesis failures at scale; the
//     framework's batched-job design already accommodates this
//   - Keep this brief — it is more of a "the instrument works"
//     statement than a scientific finding

// --- FINDING 2: DSP count as primary predictor ---
// WHAT: ΔP scales broadly linearly with DSP count on both platforms,
//   but within-bracket spread is substantial, showing DSP alone is
//   insufficient.
// HOW TO COVER:
//   - Frame positively: the linear trend validates the framework's
//     choice to use DSP count as the primary independent variable
//     and confirms the theoretical model (ΔP ∝ switching activity ∝ DSPs)
//   - The within-bracket spread motivates the three-parameter analysis
//     (P_in, P_out, P_spatial) — without it, you would not have
//     identified the asymmetry and spatial effects
//   - Note the Arria vs Agilex scale contrast (43% vs 117% of idle):
//     both are practically relevant — Arria is in a regime where static
//     power dominates, Agilex in a regime where dynamic power dominates;
//     this has implications for energy proportionality on each platform
//   - Brief mention only of physical interpretation (switching capacitance
//     model); do not over-explain

// --- FINDING 3: L/R parallelism asymmetry ---
// WHAT: Balanced splits are most power-efficient (1.5-1.8% overhead),
//   asymmetric splits carry up to 13.9% overhead; P_out-heavy costs
//   more than P_in-heavy (0.291 W on Arria, 0.56 W on Agilex).
// HOW TO COVER:
//   - Frame as a non-obvious, practically actionable finding: a planner
//     that only optimises for DSP count would miss this effect entirely
//   - The U-shape means the CP-SAT planner's throughput objective
//     (which does not penalise asymmetry) can select configurations
//     that are suboptimal for power
//   - The directional bias (P_out > P_in) is consistent across both
//     platforms and all three Arria devices — treat this cross-device
//     consistency as evidence that the effect is structural, not noise
//   - One paragraph on the likely mechanism (weight-stationary output
//     accumulation register activity vs input routing) is appropriate
//     here — it is the one asymmetry finding that has a clean enough
//     architectural explanation to be worth stating briefly
//   - Caveat: the extreme brackets (n=5-9) should not be over-interpreted;
//     the quantitative overhead values (13.9%, 9.6%) are indicative,
//     not precisely estimated
//   - Practical implication: adding a light asymmetry penalty to the
//     CP-SAT objective could recover 5-14% power efficiency for free

// --- FINDING 4: Spatial parallelism scaling ---
// WHAT: ΔP is linear in P_spatial within every channel pair (R²=0.993
//   Arria, 0.864 Agilex); the per-pair slope scales quadratically with
//   P_in × P_out on Arria, nearly linearly on Agilex.
// HOW TO COVER:
//   - The linearity finding is the most structurally clean result in
//     the thesis: it holds across 46 Arria pairs and 28 Agilex pairs
//     with near-universal high R², across two device families
//   - Frame it as confirming that P_spatial acts multiplicatively —
//     consistent with the structural replication model of the NADA
//     hardware (each P_spatial unit is a full kernel replica)
//   - The quadratic slope-vs-DSP relationship means the three parameters
//     interact: you cannot predict power from P_spatial alone without
//     knowing the channel pair; this is a modelling insight for anyone
//     building a power model on top of the framework's measurements
//   - The Arria vs Agilex curvature difference (1.37e-4 vs 6.28e-6) is
//     interesting but the explanation is speculative — keep to 1-2
//     sentences suggesting possible architectural reasons without claiming
//     to have proven them
//   - Note the co-occurrence of high P_spatial with small channel pairs
//     as a DSP budget constraint (CP-SAT planner behaviour), and point
//     out that this creates a regime gap in the data: large-channel +
//     high-spatial is not represented because it is physically impossible
//     on these devices

// --- FINDING 5: Hardware-pressure overhead ---
// WHAT: Hardware-pressure configurations show ~34.6% excess ΔP at
//   equivalent DSP count; the two contributing factors (channel count
//   and operating mode) cannot be isolated from this data.
// HOW TO COVER:
//   - Be explicit that this is a limitation of the experimental design,
//     not a clean finding — three factors were intentionally combined
//     (channel count C=280, inference-only mode, and P_spatial restricted
//     to {1,2} to force higher L/R parallelism), matching real-world
//     high-utilisation inference deployments but preventing causal
//     decomposition of any individual factor's contribution
//   - The ~34.6% figure is still useful as an engineering estimate: for
//     a practitioner deploying inference-only at maximum channel count,
//     budgeting ~35% more power than the DSP-count-based baseline
//     prediction is a reasonable rule of thumb
//   - This finding motivates a future experiment: run high channel count
//     at full training mode (or low channel count at inference-only) to
//     isolate the two effects
//   - Briefly mention DSP count as an insufficient predictor when
//     channel counts and operating modes vary — this links back to
//     Finding 2 and reinforces the need for the framework's richer
//     parameter space

// --- FINDING 6: Special operating modes ---
// WHAT: Skipcenter saves −58% ΔP (well above the −33% arithmetic
//   expectation); multipumping adds +20% (well below the +100%
//   expected from doubling clock frequency).
// HOW TO COVER:
//   - Frame both as demonstrating that the framework can successfully
//     isolate operating mode effects: same geometry, same parallelism,
//     different mode → clean measurement of mode impact
//   - For skipcenter: state that the 58% saving substantially exceeds
//     the 1/3 arithmetic fraction; attribute briefly to weight-stationary
//     pipeline effects (weight registers, accumulation chains, M20K
//     access — one sentence each is enough); note this makes skipcenter
//     a high-value energy optimisation if semantically acceptable for
//     the application
//   - For multipumping: state the 20% overhead vs 2× clock frequency;
//     briefly explain via C·V²·f — only DSP clock domain doubles, other
//     power components unaffected; this places a rough upper bound on
//     the DSP contribution to total ΔP (~20%)
//   - Note the asymmetry: skipcenter saving is 3× larger than
//     multipumping overhead in absolute terms; but they are not
//     interchangeable trade-offs — skipcenter modifies the mathematical
//     output; multipumping is correctness-preserving
//   - Do not overstate the generalisability: both evaluations are on
//     Arria only, at baseline channel counts; behaviour at hardware-
//     pressure scale or on Agilex is unmeasured


// ============================================================
// SECTION 2 — NOTES FROM TRIMMED RESULTS (mechanistic detail)
// Expand selectively; one short paragraph per finding above.
// ============================================================


// --- General Results ---

// Agilex synthesis/test failure rate
// - Agilex had notably lower synthesis success (90.1%) vs Arria (99.0%)
// - Larger Agilex fabric → greater routing and placement complexity,
//   especially for high-parallelism configurations → higher failure rate
// - Worth discussing: does this represent a practical barrier for
//   automated deployment on high-capacity FPGAs?

// Test duration scaling
// - Agilex total per-run duration 3.7× longer than Arria (3552 vs 956 min)
// - Dominant bottleneck shifts from hardware testing (Arria: 68.7%)
//   to HDL generation + synthesis (Agilex: 75.2% combined)
// - Attributable to larger fabric requiring more complex routing/placement
//   for timing closure
// - Implication for the NADA framework scalability: automated measurement
//   campaigns on larger devices face super-linear runtime growth

// DSP utilisation overhead (Arria)
// - Constant ~53 DSP overhead below DSP_theoretical ≈ 1000 reflects
//   control logic, pipeline registers, and routing resources introduced
//   during synthesis that are not captured by the theoretical estimate
// - Spike at near-device-limit (88–89% utilisation): overhead jumps to
//   284 and 251 DSP → consistent with routing congestion and resource
//   competition as the design approaches device capacity
// - Despite the overhead spike, ΔP continues to scale linearly at these
//   high utilisation points → power behaviour is governed by active
//   switching, not by the resource overhead itself

// Arria vs Agilex ΔP scale
// - At peak, Arria ΔP ≈ 43% of idle: convolution adds a substantial but
//   sub-dominant switching component on top of static device power
// - At peak, Agilex ΔP ≈ 117% of idle: most demanding configurations
//   more than double idle power draw, driven by the much larger
//   parallelism factors accessible on the higher-capacity platform
// - This contrast has implications for energy-proportional computing:
//   at high utilisation, Agilex's dynamic range is much wider, making
//   power draw a stronger function of the parallelism configuration


// --- Hardware Pressure ---

// The ~34.6% excess at DSP ≥ 200 cannot be decomposed from the data
// alone, since hardware-pressure configurations differ from baseline in
// both channel count (C_in = C_out = 280 vs 88) and operating mode
// (inference-only vs full training). Possible interpretations:
// - Higher channel counts → more on-chip memory (M20K) activity for
//   weight buffering and activation storage → additional dynamic power
//   beyond what DSP count alone predicts
// - Inference-only mode disables the backward pass → fewer operations
//   per forward pass compared to full training at the same DSP count;
//   paradoxically this could mean hardware-pressure achieves more forward-
//   pass work per DSP unit, driving higher power at equivalent synthesis DSP
// - The two effects likely compound; a controlled experiment varying
//   only channel count (or only operating mode) would be required to
//   isolate contributions
// - Practical implication: DSP count alone is an insufficient predictor
//   of power when channel counts and operating mode differ


// --- L/R Asymmetry ---

// Why does P_out-heavy cost more than P_in-heavy?
// - In weight-stationary dataflow, output channels accumulate partial
//   results across the full input channel depth; a larger P_out means
//   more simultaneous accumulation paths and more register activity in
//   the output accumulation stage
// - A larger P_in, by contrast, widens the input data path but does not
//   increase the number of independent accumulation trees — partial sums
//   from multiple input channels are folded into the same output registers
// - Net effect: P_out expansion adds more stateful register activity;
//   P_in expansion adds more data routing but with less register overhead
// - The 0.291 W directional excess (Arria) and 0.56 W (Agilex) are
//   consistent with this interpretation across both platforms

// Device-level overhead offset in the U-shape plot
// - Arria 2 consistently shows higher absolute overhead than Arria 1 and 3
// - Attributed to the configuration set allocated to Arria 2, not a
//   hardware-specific property — trend shape is identical across devices
// - Confirms U-shape is a structural feature of the parallelism space,
//   not a device artefact

// Why are extreme-asymmetry brackets under-represented (n=5–9)?
// - Extreme splits require one factor to be very small relative to the
//   other (e.g. P_in=1, P_out=56), achievable only for a small number
//   of divisor combinations within the DSP budget
// - Does not affect validity of the comparison, but means extreme-bracket
//   averages (13.9%, 9.6%) are based on fewer samples and should be
//   interpreted with appropriate caution


// --- Spatial Parallelism ---

// Why does ΔP scale linearly with P_spatial within a fixed (P_in, P_out)?
// - P_spatial replicates the entire convolution kernel across neighbouring
//   spatial positions; each additional unit instantiates an additional
//   complete set of DSP multipliers and accumulators
// - This is a direct structural replication, not a time-sharing scheme,
//   so power scales proportionally — consistent with a multiplicative model

// Why does the spatial slope scale quadratically (not linearly) with P_in × P_out on Arria?
// - Each DSP block in a kernel replica performs P_in × P_out multiply-
//   accumulate operations per output pixel; a larger channel-parallelism
//   product means each spatial replica is denser in active computations
// - The quadratic term likely reflects interactions between spatial
//   replication and the channel-level data routing fabric: wider channel
//   pairs create a larger input broadcast network, and each additional
//   P_spatial replica must be fed from this network, multiplying the
//   routing activity nonlinearly
// - Agilex shows much smaller curvature (6.28e-6 vs 1.37e-4), suggesting
//   the Agilex DSP and routing architecture distributes the spatial fan-out
//   more efficiently, or that the wider domain dilutes any quadratic term
//   into an effectively linear regime over the measured range

// Why do R² values degrade at small P_in × P_out on both platforms?
// - At low channel-parallelism products, absolute ΔP values are small;
//   the fixed noise floor from power sampling constitutes a proportionally
//   larger share of the signal, degrading the apparent linearity
// - Arria: degradation below P_in × P_out ≈ 15; Agilex: below ≈ 40
// - The wider Agilex noise threshold is consistent with Agilex's lower
//   sampling rate (0.04 Hz vs 0.1 Hz), which produces fewer samples per
//   measurement and higher relative uncertainty in ΔP estimates

// Why do high P_spatial values co-occur with small channel-parallelism pairs?
// - Configurations with large channel pairs exhaust the device's available
//   DSP budget at lower P_spatial values; high P_spatial is only feasible
//   when the per-replica DSP footprint (P_in × P_out × k_h) is small enough
//   to fit multiple replicas within the device
// - This is a constraint imposed by the CP-SAT planner, not a measurement
//   artefact: large P_out × P_in leaves no DSP headroom for P_spatial > 1

// Agilex vs Arria quadratic curvature difference
// - Agilex domain extends to P_in × P_out = 303 vs Arria's 56
// - Even at much larger channel products, Agilex slope remains nearly linear
// - Possible explanation: Agilex DSP blocks are larger and handle wider
//   multiplications natively, reducing the additional routing overhead per
//   replica compared to Arria's smaller DSP primitives
// - Alternative: the Agilex CP-SAT planner assigns P_spatial differently
//   due to differing resource constraints, selecting configurations that
//   happen to fall in a near-linear regime of the slope-vs-DSP relationship


// --- Special Operating Modes ---

// Why does skipcenter reduce ΔP by 58% when only 1/3 of MAC operations are removed?
// - In weight-stationary dataflow, the center-pixel weights are loaded into
//   registers at the start of each output tile and broadcast across the
//   spatial window for multiple cycles
// - Skipping center eliminates not just the multiply operations but also:
//   (a) the register load and broadcast activity for center-pixel weights,
//   (b) the partial accumulation into the output feature map for that position,
//   (c) the associated data movement in the DSP accumulation chain
// - The combined reduction in switching activity across the full pipeline
//   substantially exceeds the 1/3 arithmetic fraction
// - Additional factor: the M20K tile storing center-pixel weights is
//   no longer accessed, reducing memory dynamic power

// Why is the multipumping overhead ~20% rather than ~100%?
// - Multipumping doubles the DSP clock frequency (2 × f_clk), so DSP
//   dynamic power approximately doubles (P_dyn ∝ C · V² · f)
// - However, DSP switching is only one contributor to total ΔP;
//   the remainder — clock tree distribution, routing, on-chip memory,
//   I/O activity, static leakage — is unaffected by the DSP clock domain
// - The ~20% overhead implies that, at baseline parallelism levels, DSP
//   switching accounts for roughly 20% of total active power increase
// - At higher DSP utilisation the absolute overhead grows but the
//   percentage stabilises, consistent with DSP fraction remaining roughly
//   constant across the measured DSP range

// Practical implication of the asymmetry between the two modes
// - Skipcenter offers a much larger power saving (−58%) than multipumping
//   incurs overhead (+20%), but they are not symmetric trade-offs:
//   skipcenter changes the mathematical result of the convolution
//   (center pixel is not accumulated), while multipumping preserves
//   correctness at the cost of power
// - From a framework perspective, skipcenter is only applicable to
//   architectures where center-pixel omission is semantically acceptable
//   (e.g. separable or depth-wise variants); multipumping is a general
//   throughput optimisation with a bounded power cost


// ============================================================
// SECTION 3 — CONCLUSION BULLET POINTS
//
// The conclusion should be concise (~1 page). It summarises
// what was built, what the measurements showed about it, and
// where the work naturally leads. No new arguments or findings.
// ============================================================

// --- What the framework contributes ---
// - An automated end-to-end pipeline for synthesising, deploying, and
//   power-measuring parameterised convolution layers on FPGAs, requiring
//   no manual intervention between parameter specification and result
// - A structured measurement space covering three parallelism parameters
//   (P_in, P_out, P_spatial), two device families (Arria 10, Agilex 7),
//   and three operating modes (baseline, inference-only, skipcenter,
//   multipumping) — 1440 baseline permutations in total
// - A repeatable measurement methodology: mean run-to-run ΔP difference
//   of 0.019 W on Arria, well within measurement jitter

// --- What the measurements demonstrate about the framework's utility ---
// - The framework successfully captures the primary DSP-driven power trend
//   as well as finer-grained effects (asymmetry, spatial scaling, mode
//   impact) that would not be visible from synthesis estimates alone
// - Three quantitative findings with direct practical value:
//     (a) Balanced channel splits are 5–14% more power-efficient than
//         asymmetric splits at the same DSP count — actionable for planner
//         objective design
//     (b) P_spatial scales ΔP linearly and predictably within any channel
//         pair — enables a simple multiplicative power model
//     (c) Skipcenter reduces power by ~58%, far exceeding the arithmetic
//         saving — valuable for energy-constrained deployment decisions
// - Cross-platform consistency: Arria and Agilex show the same qualitative
//   trends, suggesting the measurement approach generalises across device
//   families despite different DSP architectures

// --- Limitations to acknowledge ---
// - Measurements are restricted to 3×3 kernels and 14×14 spatial resolution;
//   generalisation to other geometries is not validated
// - Hardware-pressure and operating mode experiments were Arria-only;
//   Agilex behaviour under those conditions is unmeasured
// - The HW-pressure experiment confounds channel count and operating mode;
//   their individual contributions are not separable from this data
// - Agilex DSP overhead could not be validated due to Quartus primitive
//   reporting differences; power measurements remain valid but the
//   resource accounting tool is limited to Arria for now
// - The framework measures steady-state power, not transient or
//   energy-per-inference; for latency-constrained workloads, energy
//   efficiency (J/inference) would be the more relevant metric

// --- Future work ---
// - Extend to larger kernel sizes (5×5, 1×1) and larger spatial resolutions
//   to test generalisability of the DSP-linear and spatial-multiplicative trends
// - Isolate the channel-count and operating-mode contributions to
//   hardware-pressure overhead with controlled single-variable experiments
// - Run Agilex skipcenter and multipumping experiments to test whether
//   the mode impact scales similarly on the larger platform
// - Use the measured asymmetry and spatial slope relationships as training
//   data for a lightweight power prediction model (e.g. quadratic regression
//   on P_in, P_out, P_spatial) and evaluate prediction accuracy
// - Add an asymmetry penalty term to the CP-SAT planner objective and
//   measure the resulting power reduction at equivalent throughput
