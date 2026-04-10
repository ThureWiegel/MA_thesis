= Measurement Results

0. Introduction, summary of tests, Arria as main tests, Agilex as control, opmodes
1. General results, testing durations, failed test statistics,  <- one test fpga disconnected
    - [successful/failed test table, total/failed runs per test]
2. Overview, average power increase, max power increase
    - Device comparison, offsets, consistency (validation runs)
    - [P vs DSP]
    - [per device statistics (mean median max, n)]
    - [validation run comparison, per device]
    - [table showing dsp overhead vs theoretical]
3.  hardware pressure scaling against baseline
    - [P vs DSP baseline vs hw pressure scaling]
4. Left/right channel par assymetry
    - [J% offset vs assym factor]
    - [delta J mirrors at same DSP]
    - [comparison with Agilex]
5. Spatial par impact
    - [slope vs compute]
        - [residuals vs assym factor]
    - [spatial impact on P at different dsp brackets]
    - [comparison with Agilex]
6. Special op modes
    - Skipcenter
    - multipumpingv 