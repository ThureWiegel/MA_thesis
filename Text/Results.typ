= Measurement Results <sec-results>

This chapter presents the results of the automated measurement campaign described in @sec-methodology, covering 1440 baseline configurations across Arria 10 and Agilex 7 device families together with operating mode evaluations on a subset of Arria 10 configurations. Results are organised into four sections: general campaign statistics and power characteristics (@sec-general-results), the effect of channel parallelism asymmetry on power draw (@sec-lr-asymmetry), the scaling of power with spatial parallelism (@sec-spatial-par), and the impact of special operating modes (@sec-opmodes). Arria 10 forms the primary measurement platform, providing three certified devices and the full range of baseline, operating mode, and validation runs; Agilex 7 contributes baseline measurements that allow cross-platform comparison of key trends.

// 0. Introduction, summary of tests, Arria as main tests, Agilex as control, opmodes
1. General results, testing durations, failed test statistics, <- one test fpga disconnected
    - [successful/failed test table, total/failed runs per test] ✅
    - [total test duration dist by device class] ✅
2. Overview, average power increase, max power increase
    - Device comparison, offsets, consistency ✅
    - [P vs DSP] ✅
    - [per device statistics (mean median max, n)] ✅
    - [validation run comparison, per device] ✅
    - [table showing dsp overhead vs theoretical] ✅ (plot of actual vs theoretical)
3.  hardware pressure scaling against baseline
    - [P vs DSP baseline vs hw pressure scaling] ✅
4. Left/right channel par assymetry
    - [J% offset vs assym factor] ✅
    - [delta J mirrors at same DSP] (mirror pairs) ✅
    - [comparison with Agilex] ✅
5. Spatial par impact
    - [slope vs compute] ✅
        - [residuals vs assym factor] 
    - [spatial impact on P at different dsp brackets] ✅
    - [comparison with Agilex]
6. Special op modes
    - Skipcenter ✅
    - multipumping ✅

(Important Img: AvgDeltaP vs binned DSP)


This section presents the results of the measurment campaign conducted on Arria and Agilex class devices. As described in @methodology, the main focus of these tests was on Arria devices, with Agilex serving as a control group. For Arria, these test included the baseline measurmeents to gather broad data and cover a wide range of configurations, tests targeting near-limit hardware utilization, special operating modes and validation runs to confirm the consistency of the measuring framework described in @framework. 


== General results
- total runs, how many permutations, reminder: 80/device arria, 120/device agilex
- @tab-results-overview-(arria/agilex) success (synthesis,tests) rates per device class, per device, for baseline runs
- Runs with DeltaP < 0.3 W dropped from results, to limit impact of jitter and outliers, as discussed in @sec-metrics
- @fig-test-duration comparison Arria/Agilex test duration, with breakdown of phases
- @power-scatter-arria DeltaP vs DSP, shows relatively tight grouping but variations at same DSP bracket
- @tab-theoDSP-actualDSP-arria Arria comparison between theo DSP and design DSP, shows consistent iverhead, avg 50 DSP, except over 1000 DSP, where stays near theoretical limit
- @tab-device-stats Per device stats, mean/median/max
    - @tab-validation-baseline Validation runs for baseline configs (0.067W mean difference across runs and devices, range: 0.041-0.094 W)
    - @fig-avg-bin-dsp-repeat shows extremely tight grouping between runs for same configs


 

                The testing campaign included a total of 10 measurment runs, as defined in @methodology, with 240 permutations tested for each run. @tab-results-overview summarizes the success rates for all tests, split by device group and test type. The overalll success rate for all test runs was 99%, with on 713/720 runs for Arria devices and 649/720 (90.1%) runs for Agilex devices completing successfully. This assessment doesn't account for outlier results and erronious measurments but counts all measurmeents that returned data successfully. During testing, one device of the Arria class experienced a disconnect, which lead to a failed measurement run. However, since bitsream generation had completed successfully, measurements could be restarted without the need for bitstream regeneration and changes to the tested configuration.

                As discussed in @sec-metrics, some devices experience significant jitter, making power measuremens imprecise and leading to outliers. To limit impact of such measurments, durting post processign results with Deplta P < 0.3 W were dropped from the results

                In X of Y test runs the hardware completion signal was not received by the measurement client within the timeout window; in all such cases the active measurement period had elapsed and the recorded data was retained without modification. In Z of Y test runs the start signal failed to be registerd by the device, leading to the layer calculation never being intiated, recorded data therefore only contains the initial idle power measurment. No computaion means little change in P, therefore runs caught and removed by filtereing step mentioned above.

                From XX total runs for Arria class devices, after filtering, XX valid runs were retained for analysis, with an average of XX runs per device. For Agilex class devices, from XX total runs, XX runs were retained after filtering, with an average of XX runs per device.

                <tab-results-overview> ✅
                - avg. total test duration for Arria was approx 950min (15.8h) per run, for Arria approx 3550min (59.2h) per run. @fig-test-duration shows the distribution of the main phases during testing (hdl generation, synthesism, measurements). Hardware testing and measurements, due to the consistent timing, stay relatively constant between the device classes, with Agilex boards taking slightly longer du to testing 120 permuations per device compare to Arrias 80 permutations. The biggest increase in duration for Agilex comes from hdl generation and synthesis, with the increased routing and placement complexity leading to a XX times increase in duration for these phases compared to Arria devices.
                <fig-test-duration> ✅
                - For arrai devices, tests across the whole configuration space showed consistent measurements, with changes in measurment jitter as shown in @sec-metrics. @fig-power-scatter-arria shows the tight grouping of measured values for each device class. Meaured power values for Arria range from XX W to XX W, with an average increase of XX% / XX W compared to baseline. @tab-power-dsp-util shows average and max power in context of used DSP blocks (W increase for % of DSP used)
                <fig-power-scatter-arria> ✅
                <tab-power-dsp-util> ✅
                - Agilex devices similar grouping, @fig-power-scatter-agilex, but with a higher overall power increase compared to the baseline, jitter as shown in @sec-metrics. Agilex ranges from XX W to XX W, with an average increase of XX% / XX W compared to baseline. @tab-power-dsp-util-agilex shows the power increase for Agilex devices in context of used DSP blocks. 
                <fig-power-scatter-agilex> ✅
                <tab-power-dsp-util-agilex> ✅
                Validation runs for Arria devices, as shown in @fig-validation-arria, confirm the consistency of the measuring framework. For tests same layer configuraitons used per device, but bitstreams regenerated to chekck across sperate test runs. For each device, test very consistent, with same trends and tight grouping for the same permutations across runs. @tab-validation-overview-arria shows the tested ranges for each device, and mean/median measured power deltas. Across all three devices, mean power differed by only 0.067W, which is within average p2p jitter for Arria devices. 
                <tab-validation-overview-arria> ✅
                For Arria devices, DSP utilization overhead between theoretical (P) and measured is, as shown in @tab-dsp-overhead. Exemplary configurations chosen to cover full width of configuration space and theiretical harware usage. The overhead stays constant at avg 50 dsp over theoretical, for all configurations below 1000 theorethical dsp. over 1000, overhead jumps to of 270 dsp, with apparent roofline at approx 90% of avaialble. 
                <tab-dsp-overhead-arria>✅<tab-dsp-overhead-agilex> ✅
                Power usage scales with DSP utilization, holds true at near max hardwar utilization, as shown in @fig-power-dsp-scaling, with a clear increase in power usage as DSP utilization approaches maximum. However, the rate of increase is not linear, with a more pronounced increase observed at higher DSP utilization levels.
                <fig-power-dsp-scaling> ✅





== hardware pressure scaling
- @fig-avg-bin-dsp-hwpressure shows impact of hw pressure on whole dsp range compared to baseline



                Comparing hwpressure test runs per device against whole baseline test set. As shown in @fig-hw-pressure-scaling, power usage increases with hardware pressure, average increase of 0.8W over whole Arria conigurations. Percentage increase stays approx constant at 30% over baseline throughout the DSP utilization range
                <fig-hw-pressure-scaling> ✅




== Left/right channel parallelism
- @fig-norm-asym-powerovermin shows average power increase over most efficient configuration for normalized assym factor (normalized against l/rdsp to limit impact of small dsp configs)
- @fig-assym-dist-percentage shows percentage of impact of assym factor on total power compared to most efficient device, slight trend towards higher assym factors drawing avg more power
- @fig-mirror-pairs compares mirror l/r pairs (same pspatial), across all devices, at 0.8 assym+ approx 0.29W increase for p_out heavy configs




                Power increae compared to assymetry factor, as shown in @fig-assym-power. Factor derived from L/R channel parallelism, with 0 being balanced, negative values indicating left channel leaning assymetry, positive values indicating right channel dominance. Average power increase percentage derived from measurments power increase over most efficient configuration in relation to active power. 
                For Arria devices, at high Asym factors assym > |0.8| on average 2-3% more increase compared to most efficent configuraion, Arria 1,2 show clear trends, Arria3 shows roughtly half the increae (1%) at high assym factors.
                <fig-assym-power> ✅
                Agilex devics show similar trend, with increase of 1-2% at high assym factors, but with more variability between devices. and fewer usable data points due to higher configuration spread.

                Left/right imbalance: mirror pairs with same Pspatial but opposite L/R par compared, over threshold assym factor: at Factor 0.8+, average power increase ouHeavy-inHeavy = 0.29W, By device: 0.27, 0.34, 0.21 W. This scales with assym factor, higher assym produces higher l/r power delta, vice versa. 
                <tab-mirror-pairs> ✅

                <plot-assym-offset-factor> ✅ shows the per device relationship between asyym factor and in/out power delta. Arria2 is outlier, but as shown in @fig-assym-dist, lower assym factors arounf 0.4-0.7 not covered by many configurations, hence jitter and artifacts having more of an impact.
                Agilex show similar trend, but with higher increase of 0.55W at 0.8 assym factor. Likely due to total power delta spread being higher.

                Agilex: similar trend, at extreme asymmetries, average power increase over most efficient of 1-2% depending on device, 


== Spatial parallelism
- @fig-spatial-scaling example of scaling
- @tab-spatial-r2 shows very linear scaling with Pspatial
- @fig-spatial-dsp shows slope of Pspatial for DSP range, trend curve upwards, indicating higher impact at high compute levels




                Looking only at configurations with same L/R par but changing spatial par, with at least 3 unique configurations per device. Shows clear increase of power draw with Pspatial. Exceptionally linear, average r2 of all valid permutations is 0.993 for 46 L/R pairs. 
                While sscales linearly, slope/amount of increase for Pspatial changes with compute util of LR channels. Higher LR combinations show higher Pspatial impact. This trend not linear, but quadratically increasing, with Pspatial having more of an impact on power at higher compute levels. Slope from 0.04 W per spatial step (spatial +1), to 0.6W perspatial step. @fig-spatial-slope-dsp shows relationship between slope of power increase per spatial step and DSP utilization of the configuration, with a clear increase in slope as DSP utilization increases.
                <fig-spatial-slope-dsp> ✅

== Special operating modes
- @fig-avg-bin-dsp-mp baseline vs mp
- @fig-avg-bin-dsp-skipcenter baseline vs skipcenter



                - multipumping: multipumping mode shows a significant increase in power consumption with average increease in deltaP of 19.29% compared to baseline. THis increase is consistent across the whole device DSP utilization range, and across different boards with different layer permutations. Test was trughput controlled, with same numebr of frames calculated for both
                <fig-multipumping-power> shows like-for-like comparison between mp and baseline power. 

                -skipcenter: skipcenter mode shows great efficiency improvements compared to baseline, accross whole dsp range average 58.1% decrease in delta P compared to baseline. When looking at more robust DSP>200 range, consistent decrease of 60-70%. 1/9 reduction in macs could only account for 11% decrease, and memory most impactful, this indicates skipcenter optimizing memory accces and dataflow more fundamentally, i.e. by improving tiling of parameters and activations on m20k blocks