== Research Gap <sec-research-gap>

=== From Prior Work to Open Questions

The preceding sections show substantial progress in FPGA CNN acceleration, but they also reveal a mismatch between what is optimised and what remains unmeasured. Most studies optimise for throughput at selected operating points @APSB18 @GZY19 @NVSM17. The resulting literature is strong on performance scaling, yet weaker on systematic energy-first interpretation at layer level.

=== Gap 1: Layer-Level Granularity

Existing evaluations rarely report broad sweeps over feasible $(P_"in", P_"out", P_"spatial")$ combinations on realistic layer sets under one protocol. Without that granularity, it is difficult to determine whether two throughput-similar configurations are also energy-similar.

=== Gap 2: Parallelism Asymmetry at Fixed Compute Product

Representative mapping work by @ZLS15, @SCD16, and @MCL17 emphasises throughput-oriented factor selection. Under this objective, alternative splits with similar aggregate compute are often treated as equivalent. The energy implications of those alternative splits remain insufficiently isolated in prior FPGA layer-level studies.

=== Gap 3: Training-Mode Evidence

Inference dominates reported FPGA accelerator evaluations @APSB18 @Umu17 @Dur18. Training-mode execution introduces additional backward/update computation and data movement, potentially altering energy ranking between configurations. While @GZL24 indicate strong configuration sensitivity in training contexts, equivalent FPGA layer-level evidence remains limited.

=== Gap 4: Reproducibility and Automation

Many empirical studies rely on bespoke scripts and selected operating points, which complicates replication and large-scale comparative analysis @VKB18 @Red20. A CI/CD-integrated, automatically reproducible pipeline that applies a uniform measurement protocol across many generated hardware variants, generating, synthesising, deploying, and measuring each configuration without manual intervention, is still uncommon in the cited FPGA CNN literature.

=== Thesis Contribution Mapped to the Gaps

#figure(
	table(
		columns: 2,
		align: (left, left),
		table.header(
			[*Gap*], [*Thesis contribution*]
		),
		[Layer-level granularity missing from most FPGA CNN studies @APSB18 @GZY19], [Systematic sweep over feasible $(P_"in", P_"out", P_"spatial")$ tuples at layer level],
		[Energy impact of parallelism asymmetry not isolated @ZLS15 @SCD16 @MCL17], [Empirical comparison of factor splits at fixed compute product under controlled fp32 conditions],
		[Training-mode FPGA energy evidence limited @GZL24 @APSB18 @Umu17], [Characterisation in both inference and training execution modes],
		[No reproducible, large-scale measurement pipeline @VKB18 @Red20], [CI/CD-integrated pipeline: automated generation, synthesis, deployment, and measurement across all variants],
	),
	caption: [Identified gaps and corresponding thesis contributions.]
) <tab-gap-contribution-map>

Accordingly, this thesis contributes an fp32, energy-indexed configuration dataset derived from automated layer-level measurements on two Intel FPGA platforms, implemented as an extension of the NADA generation-and-execution pipeline @KKS24.
