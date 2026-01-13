Measuring Methodology description

## Chapter overview

##### 1. Measurement Overview and goals
- Purpose of measurements, what answers are expected
- Relation to research

##### 2. Measurment definition
- Overview experiment flow
- Definition of experiment sample

##### 3. Model architecture extraction
- Sources (keras, pytorch)
- Extraction workflow (onnx)
- considerations (e.g. ImageNet 224^2x3)

##### 4. Model importance analysis
- Statistical analysis of exports
- Weighted factors (static dsp cost etc)
- Finding most expensive layer params(common and expensive)

##### 5. Parameter space (range of measurements), mention common params
- Conv params
    - Kernel size
    - Channels
    - Stride, padding
    - Center skipping
- Hardware params
    - Frequency
    - Inference only
    - Multipumping

##### 6. Experimental design
- Selecting layers to test, which layers to omit (e.g. only look at K=3,5)
- Selecting sufficient # of samples
    - balance data with hardware/time constraints

##### 7. Assumptions, errors, limitations
- Thermal leakage increases over time
- Jitter changes by device (maybe measure and compare)
- Model selection bias (only most popular architecures explored)