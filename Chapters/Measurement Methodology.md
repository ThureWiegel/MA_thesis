Measuring Methodology description

## Chapter overview

##### 1. Measurement Overivew
- Purpose of measurements.
- Clarify how the methodology supports later analysis and conclusions.

##### 2. Study design and experiment flow
- End-to-end flow: model selection → layer extraction → parameter sampling → hardware tests → data processing.
- Definition of experimental units (layers, configurations, runs) and how they map to measurements.
- Controls and baselines (warmup, idle/baseline measurements, stabilization period).

##### 3. Data sources and model selection
- Sources and versions (Keras, PyTorch), selection criteria, and scope.
- Considerations (e.g., 224×224×3).
- exclusion rules for layers (depthwise, grouped, pointwise, etc.).
- Export path (framework → ONNX) and version details.

##### 5. Layer importance analysis and sampling rationale
- Statistical analysis of extracted layers to identify common and costly configurations.
- Weighting factors (e.g., static DSP cost, memory footprint) and how they influence sampling.
- Strategy to cover both typical and worst-case parameter regions. Selection of representative layers/category.

##### 6. Parameter space definitions
- Tunable params:
    - Convolution parameters:
        - Kernel size: justify common sizes (e.g., 3×3) and upper bounds (e.g., 7×7).
        - Input image size
        - Channels: device-specific constraints (SRAM budgets) with explicit memory formulas.
            - Example: mem = Ci × Co × Kw × Kh × 32.
            - Arria: ~6.9 MB SRAM (sans overhead), Agilex: ~33 MB SRAM.
        - Stride/padding: rules based on kernel size or spatial changes (e.g., stride/padding = 1 for K=3).
        - Center skipping: targeted tests on representative configurations (e.g., 3×3, higher channel counts).
    - Hardware parameters:
        - Frequency, inference-only mode, multipumping.

- Constrained params:
    - output image size
    - Left/right channel parallelism and spatial parallelism (set by framework/hardware constraints).

##### 7. Experimental design and sample selection
- Criteria for selecting layer configurations to test and reasons for omissions.
- Sampling approach (full factorial vs. stratified vs. targeted subsets).
- Balancing coverage with hardware/time constraints; minimum sample sizes for statistical confidence.

##### 8. Measurement procedure
- Test sequence: deployment, warmup, baseline capture, measurement window, cooldown.
- Synchronization strategy (start/stop signals, measurement window alignment).
- Number of runs per configuration.

##### 9. Metrics, computation, and data processing
- Metrics
- Data cleaning, outlier handling, normalization, and logging formats.
- Computation methods and units; aggregation across runs.

##### 10. Validity, assumptions, and limitations
- Thermal effects (leakage over time), device jitter, measurement noise.
- Model selection bias and generalization limits.
- Reproducibility considerations (tool versions, compiler versions, hardware revisions).