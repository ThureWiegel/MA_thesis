We thank the reviewers for their careful reading. Several concerns recur across reviews, and we address these first.

1. Layer-level characterization for network-level deployment (A, B, C)
  Our measurements show that layers with comparable nominal throughput differ in energy efficiency depending on how they are mapped onto the available resources. This relationship is not addressed directly by architecture-level optimization, and we argue that compounding layer-level optimizations yields gains independently of network-level design. On novelty: the broad relationship between parallelism, throughput, and idle power is indeed expected. What is not available a priori is the per-layer magnitude, which is what determines whether a given mapping is worth its resource cost. The contribution of the framework is a means of determining that 
  magnitude, not the discovery of the relationship itself.

2. Measurement rather than HLS/vendor power estimation (A, B, C)
  This comparison appears in the paper (Fig. 2), but we did not draw the conclusion sharply enough. Simulated total power correlates reasonably with measurement which the agreement the paper refers to; simulated delta power does not. For both quantities the spread against measurement exceeds 10% of the simulated value, and it widens with resource utilization, precisely the regime of interest. The layer-level mapping deltas reported here are smaller in absolute terms than that spread, so the effect we set out to characterize lies entirely within the simulator's error range. Vendor estimation is therefore adequate for coarse design exploration but cannot resolve the effects this work targets.

3. Figure 1 and methodology (B, C, D)
  Each configuration does produce its own separate bitstream. The reviewer's reading of the figure is understandable, as it depicts several synthesis streams running in parallel; this reflects parallel batching for test efficiency and carries no methodological meaning. The flow can be collapsed to a single data path per configuration: configuration -> synthesis -> bitstream -> measurement.

  CPF (D): the cycles-per-frame value is derived as the bottleneck among forward computation, backward computation, and any I/O line-buffer cost. In practice it is accurate to within 0.05% of the actual computation; over a 240 s test, the actual computation time for (Frequency / (CPF*time)) calculated frames deviates by at most 0.1 s from the expected.

4. Generalizability beyond CNNs (D)
  The framework is modular by construction: layer logic is implemented against a common interface and connected to the measurement client. Extending it to transformer components would require implementing those layers only, not altering the methodology or the measurement path.

5. Remaining points
  Pi_in and Pi_out are each introduced in the text at first use; we accept that this was not prominent enough given the role they play. The MobileNetV2 comparison is not throughput-normalized, which we acknowledge as an oversight. The framework depends on internal tooling that is not publicly available, so we cannot commit to a public release. The citation formatting artifacts are noted and will be corrected.

