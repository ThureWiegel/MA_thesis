== Research Gap <sec-research-gap>

The preceding sections establish that @fpga @cnn acceleration is a technically mature field with strong results in throughput scaling, dataflow optimisation, and framework automation. At the same time, they reveal a consistent asymmetry between what is optimised and what is measured. Most studies report aggregate throughput-normalised efficiency at full-network scale rather than layer-level energy (@sec-fpga-acc), parallelism factor selection treats splits at the same compute product as equivalent without isolating their energy implications @ZLS15 @SCD16 @MCL17 @APSB18 @GZY19, inference dominates reported evaluations while training-mode data movement costs remain largely uncharacterised on @fpga:pl @Hor14 @GZL24 @Umu17, and heterogeneous instrumentation boundaries make cross-study comparison unreliable for fine-grained mapping choices @Red20 @Int12 @VKB18.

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
