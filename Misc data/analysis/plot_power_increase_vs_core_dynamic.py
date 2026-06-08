import pandas as pd
import matplotlib.pyplot as plt

analysis_df = pd.read_csv("analysis_v2.csv")
analysis_df = analysis_df.dropna(subset=["core_dynamic_mw"])

# binned power_increase vs theoretical core_dynamic_mw for 100MHz, 200MHz, and 150MHz baseline
bin_width = 0.25  # watts

freq_100 = 100000000
freq_200 = 200000000
baseline_freq = 150000000
freq_order = [freq_100, baseline_freq, freq_200]

plot_df = analysis_df.copy()
plot_df["power_increase"] = pd.to_numeric(plot_df["power_increase"], errors="coerce")
plot_df["core_dynamic_mw"] = pd.to_numeric(plot_df["core_dynamic_mw"], errors="coerce")
plot_df["frequency"] = pd.to_numeric(plot_df["frequency"], errors="coerce")
plot_df = plot_df.dropna(subset=["power_increase", "core_dynamic_mw", "frequency"]).copy()
plot_df = plot_df[plot_df["frequency"].isin(freq_order)].copy()

# convert core_dynamic_mw -> watts
plot_df["core_dynamic_w"] = plot_df["core_dynamic_mw"] / 1000.0

# fixed-width bins on theoretical core dynamic power (watts)
bin_start = (plot_df["core_dynamic_w"].min() // bin_width) * bin_width
bin_stop = ((plot_df["core_dynamic_w"].max() // bin_width) + 1) * bin_width
bin_edges = [round(bin_start + i * bin_width, 6)
             for i in range(int((bin_stop - bin_start) / bin_width) + 2)]
if len(bin_edges) < 2:
    bin_edges = [bin_start, bin_start + bin_width]

plot_df["core_w_bin"] = pd.cut(plot_df["core_dynamic_w"], bins=bin_edges, right=False, include_lowest=True)
plot_df["core_w_bin_left"] = plot_df["core_w_bin"].apply(lambda iv: iv.left if pd.notna(iv) else None)

# aggregate
grp = (
    plot_df.groupby(["frequency", "core_w_bin_left"], observed=True)["power_increase"]
    .mean()
    .reset_index(name="mean_power_increase")
)

# expand to full grid
all_bin_left = pd.DataFrame({"core_w_bin_left": [round(b, 6) for b in bin_edges[:-1]]})
all_freq = pd.DataFrame({"frequency": freq_order})
grid = all_freq.merge(all_bin_left, how="cross")
grp_full = grid.merge(grp, on=["frequency", "core_w_bin_left"], how="left")

wide = (
    grp_full.pivot(index="core_w_bin_left", columns="frequency", values="mean_power_increase")
    .reset_index()
    .sort_values("core_w_bin_left")
)
wide["x_center"] = wide["core_w_bin_left"] + (bin_width / 2)

for frequency in freq_order:
    if frequency not in wide.columns:
        wide[frequency] = pd.NA

wide[freq_100] = wide[freq_100].interpolate(method="linear", limit_direction="both")
wide[freq_200] = wide[freq_200].interpolate(method="linear", limit_direction="both")

if wide[baseline_freq].notna().sum() == 0:
    wide[baseline_freq] = 0.0
else:
    wide[baseline_freq] = wide[baseline_freq].interpolate(method="linear", limit_direction="both")

print("non-null bins:", {
    "100MHz": int(wide[freq_100].notna().sum()),
    "150MHz": int(wide[baseline_freq].notna().sum()),
    "200MHz": int(wide[freq_200].notna().sum()),
})

plt.figure(figsize=(10, 5))
plt.plot(wide["x_center"], wide[freq_100], marker=".", color="blue", linewidth=1.5, alpha=1, label="100MHz")
plt.plot(wide["x_center"], wide[freq_200], marker=".", color="red", linewidth=1.5, alpha=1, label="200MHz")
plt.plot(
    wide["x_center"],
    wide[baseline_freq],
    marker=".",
    markersize=7,
    markerfacecolor="gray",
    markeredgecolor="gray",
    markeredgewidth=1.0,
    color="gray",
    linestyle="-",
    linewidth=1,
    alpha=0.4,
    zorder=30,
    label="150MHz baseline",
)

plt.xlabel(f"Theoretical Core Dynamic Power — core_dynamic_mw ({bin_width}W-wide bins, W)")
plt.ylabel("Average Power Increase (W)")
plt.grid(True, alpha=0.3)
plt.legend()
plt.tight_layout()
plt.savefig("power_increase_vs_core_dynamic.pdf")
print("Saved power_increase_vs_core_dynamic.pdf")
