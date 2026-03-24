== Power and Energy <sec-power-energy>

*Power* ($P$, in watts) is the instantaneous rate of energy transfer; *energy* ($E$, in joules) is its integral over time:

$
E = integral P(t) dif t
$

For accelerator configurations that differ in parallelism factor, and therefore in execution time for a fixed workload, power alone is an incomplete comparison metric. A high-parallelism configuration may draw more power but finish faster; whether it is more energy-efficient depends on the product of both. Energy is the correct figure of merit when comparing configurations that perform the same computational task, because it captures the full cost of completing that task regardless of how long it takes @GZY19. As a practical example: a configuration drawing 5 W for 20 ms consumes 100 mJ, while one drawing 8 W for 10 ms consumes only 80 mJ; the higher-power configuration is thus more energy-efficient.

// [FIGURE: Power decomposition bar chart — device static / design static / design dynamic stacked, with baseline subtraction arrow showing the workload delta.]

=== Static Power

Static power draw in most integrated circuits arises from leakage current through transistor junctions regardless of switching activity. Intel @fpga:pl decompose static power into two distinct components @Int12. *Device static* is the baseline leakage of the unprogrammed silicon (a function of die area, process node, and junction temperature) and is constant for a given device at a given temperature. *Design static* is the additional leakage attributable to the programmed fabric: every @sram configuration cell, every routing multiplexer transistor, and every instantiated hard block (@dsp, M20K, I/O) contributes a small but non-zero leakage current. Design static therefore scales with the size and resource utilisation of the loaded bitstream: a configuration with a larger $P_"in" times P_"out"$ product instantiates more @dsp blocks, programs more routing multiplexers, and uses more M20K blocks, raising design static power even when no data is flowing through the design.

Static power is temperature-dependent: leakage current increases with junction temperature as subthreshold conduction rises, so the static baseline of a running device drifts upward as it heats from its initial state to thermal equilibrium @Int12. This thermal drift must be accounted for in any power measurement methodology; the approach taken for this study is discussed in @sec-measurement.

=== Dynamic Power

Dynamic power is dissipated when logic nodes switch state, charging and discharging associated capacitances. The standard CMOS model is @AN04:

$
P_"dynamic" = alpha dot C dot V^2 dot f
$

where $alpha$ is the switching activity factor (the fraction of nodes that switch each clock cycle, $0 <= alpha <= 1$), $C$ is the total switched capacitance, $V$ is the supply voltage, and $f$ is the clock frequency. Voltage is fixed by the process node; frequency is a design parameter; $alpha$ and $C$ are determined by the circuit and how it is driven.

In @fpga:pl, the dominant contributor to switched capacitance is the programmable routing fabric, not the logic cells themselves. Empirical measurements on commercial @fpga:pl consistently find that 50-70% of total dynamic power is dissipated in the interconnect network @SKH02. This result can be explained by the composition of @fpga routing: wire segments are longer than in equivalent @asic:pl (because programmable routing requires additional silicon area for @sram configuration cells and pass-transistor switches) and a large fraction of those switch capacitances are driven on every transition @AN04. As discussed in @sec-fpga-alm, programmable routing accounts for over 50% of total fabric area @BB21, which directly implies it carries the majority of switched capacitance. Intel-specific power modelling confirms routing as the dominant dynamic power component in Stratix- and Arria-family devices @Int12.

The implication for @cnn accelerator design is that reducing data movement through the routing fabric, through improved dataflow, tiling, or reduced fanout, can lower dynamic power even while maintaining the same @mac throughput @AN04 @CKES16 @GZY19.

=== Switching Activity and Data Movement

The switching activity factor $alpha$ is not determined by the computation alone: it depends on how data moves through the fabric. Each clock cycle, the @mac array must be fed from on-chip buffers via routing wires. As established in @sec-parallelism-dims, the number of data transfers per cycle scales with $P_"in"$ and $P_"out"$: larger parallelism factors drive more values through more routing paths per cycle, increasing $alpha$ and therefore $P_"dynamic"$. This occurs even when total @mac count is held constant: two configurations performing the same total number of @mac:pl over the same workload can have different power profiles if their memory access patterns differ.

This decoupling of compute and communication power is the fundamental reason that parallelism strategy affects energy independently of throughput, and it is the primary motivation for the empirical characterisation in @methodology. Analytical models that predict power from @mac count or resource utilisation alone cannot capture this effect, because $alpha dot C$ is layout-dependent and cannot be reliably predicted from the @rtl description before synthesis and place-and-route @AN04.

=== Measurement and Baseline Subtraction <sec-measurement>

Board-level power measurement (monitoring voltage and current on the @fpga's core supply rails) captures total device power: device static, design static, and design dynamic combined. It is the natural measurement approach for this framework because it accounts for all power components without assumptions about which are active; on-chip voltage sensors provide higher temporal resolution but measure only a subset of rails and may miss significant contributors @Int12.

Since total board power includes a large static offset, the workload's dynamic contribution must be isolated by *baseline subtraction*: measuring idle power with the target bitstream loaded and all clocks running, then subtracting from the active-computation measurement:

$
Delta P = P_"active" - P_"idle"
$

This $Delta P$ isolates the switching activity introduced by the computation from both device static and design static @Int12. Because design static scales with the programmed design, not with data activity, it is present in both measurements and cancels in the subtraction, leaving only the dynamic workload component.

Crucially, because design static varies between configurations (larger designs have higher design static @Int12), the baseline must be measured for each configuration individually using the same bitstream. A single universal idle floor cannot be subtracted across different parallelism settings without introducing a systematic error proportional to the design size difference.

Temperature introduces a further subtlety: because leakage is temperature-dependent, a baseline measured before thermal equilibrium is reached will underestimate the true idle power at operating temperature, inflating the apparent $Delta P$. This is addressed in the measurement methodology by allowing both idle and active phases to reach thermal equilibrium within the same continuous test run before sampling, so that both measurements reflect the same junction temperature. The resulting workload energy for a single forward pass is then:

$
E_"workload" = Delta P times t_"execution"
$

where $t_"execution"$ is measured concurrently. The full measurement protocol, instrumentation setup, and validation procedure are described in Chapter 5.
