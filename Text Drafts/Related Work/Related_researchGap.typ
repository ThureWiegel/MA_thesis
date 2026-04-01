== Research Gap <sec-research-gap>

The preceding sections establish that @fpga @cnn acceleration is a technically mature field with strong results in throughput scaling, dataflow optimisation, and framework automation. At the same time, they reveal a consistent asymmetry between the objectives that guide design decisions and the evidence available to evaluate their energy consequences. Four specific gaps emerge from this review.

First, existing evaluations rarely report broad sweeps over feasible $(P_"in", P_"out", P_"spatial")$ combinations on realistic layer sets under a single controlled protocol. Aggregate efficiency metrics at full-network scale remain the dominant reporting level (@sec-fpga-acc), making it difficult to determine whether two throughput-similar configurations are also energy-similar.

Second, parallelism factor selection is consistently framed as a throughput optimisation problem in which alternative splits at the same compute product are treated as equivalent @ZLS15 @SCD16 @MCL17. As argued in @sec-fpga-acc, these splits differ in memory access pattern, routing topology, and switching activity, yet their energy implications have not been systematically isolated in prior @fpga layer-level work @APSB18 @GZY19 @VKB18.

Third, inference dominates reported evaluations. Training-mode execution introduces fundamentally different data movement, and the cost disparity between arithmetic and memory access means these differences cannot be extrapolated from inference measurements @Hor14 @GZL24. Equivalent @fpga layer-level training evidence remains limited @APSB18 @Umu17 @Dur18.

Fourth, heterogeneous instrumentation boundaries across studies make cross-publication comparison unreliable for fine-grained mapping choices @Red20 @Int12. A CI/CD-integrated pipeline applying a uniform protocol across all configurations under study is still uncommon in the cited literature @VKB18 @Red20.

=== Thesis Contributions

@tab-gap-contribution-map maps each identified gap to the corresponding contribution of this thesis.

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

Accordingly, this thesis contributes an fp32, energy-indexed configuration dataset derived from automated layer-level measurements on two Intel FPGA platforms, implemented as an extension of the @nada generation-and-execution pipeline @KKS24. The dataset covers both inference and training execution modes, spans a systematic range of parallelism configurations per layer, and is produced under a single measurement protocol that ensures internal comparability across all reported results.
