import pandas as pd
import matplotlib.pyplot as plt

analysis_df = pd.read_csv("analysis_v2.csv")
analysis_df = analysis_df.dropna(subset=["core_dynamic_mw"])

plot_df = analysis_df.copy()
plot_df["power_increase"] = pd.to_numeric(plot_df["power_increase"], errors="coerce")
plot_df["core_dynamic_mw"] = pd.to_numeric(plot_df["core_dynamic_mw"], errors="coerce")
plot_df = plot_df.dropna(subset=["power_increase", "core_dynamic_mw"]).copy()

plot_df["core_dynamic_w"] = plot_df["core_dynamic_mw"] / 1000.0

xl, yl = (1.5, 8), (1.5, 8)
visible = plot_df[(plot_df["core_dynamic_w"] >= xl[0]) & (plot_df["core_dynamic_w"] <= xl[1]) & (plot_df["power_increase"] >= yl[0]) & (plot_df["power_increase"] <= yl[1])]
print(f"dots displayed: {len(visible)}")

plt.figure(figsize=(2.5, 2.5))
plt.scatter(plot_df["core_dynamic_w"], plot_df["power_increase"], color="blue", s=2)
plt.plot([0, 100], [0, 100], color="black", linestyle="--", linewidth=0.8, alpha=0.4)

plt.xlabel("Simulated (W)")
plt.ylabel("Measured (W)")
plt.grid(True, alpha=0.3)
plt.xlim(1.5, 8)
plt.ylim(1.5, 8)
plt.tight_layout()
plt.savefig("power_increase_vs_core_dynamic.pdf")
print("Saved power_increase_vs_core_dynamic.pdf")
