import pandas as pd
import matplotlib.pyplot as plt

analysis_df = pd.read_csv("analysis_v2.csv")
analysis_df = analysis_df.dropna(subset=["total_mw"])

plot_df = analysis_df.copy()
plot_df["active_power"] = pd.to_numeric(plot_df["active_power"], errors="coerce")
plot_df["total_mw"] = pd.to_numeric(plot_df["total_mw"], errors="coerce")
plot_df = plot_df.dropna(subset=["active_power", "total_mw"]).copy()

plot_df["total_w"] = plot_df["total_mw"] / 1000.0

xl, yl = (19, 31), (19, 31)
visible = plot_df[(plot_df["total_w"] >= xl[0]) & (plot_df["total_w"] <= xl[1]) & (plot_df["active_power"] >= yl[0]) & (plot_df["active_power"] <= yl[1])]
print(f"dots displayed: {len(visible)}")

plt.figure(figsize=(2.5, 2.5))
plt.scatter(plot_df["total_w"], plot_df["active_power"], color="red", s=2)
plt.plot([0, 100], [0, 100], color="black", linestyle="--", linewidth=0.8, alpha=0.4)

plt.xlabel("Simulated (W)")
plt.ylabel("Measured (W)")
plt.grid(True, alpha=0.3)
plt.xlim(19, 31)
plt.ylim(19, 31)
plt.tight_layout()
plt.savefig("measured_vs_theoretical_power.pdf")
print("Saved measured_vs_theoretical_power.pdf")
