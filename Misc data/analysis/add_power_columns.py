import json
import csv
from pathlib import Path

BASE = Path(__file__).parent.parent  # MA_thesis/Misc data/../ = MA_thesis

power_path = BASE / "power_summary.json"
input_csv = Path(__file__).parent / "analysis.csv"
output_csv = Path(__file__).parent / "analysis_v2.csv"

with open(power_path) as f:
    power = json.load(f)

rows = []
matched = 0

with open(input_csv) as f:
    reader = csv.DictReader(f)
    fieldnames = reader.fieldnames + ["total_mw", "core_dynamic_mw"]
    for row in reader:
        key = f"{row['model']}-{row['configuration']}"
        entry = power.get(key, {})
        row["total_mw"] = entry.get("total_mw", "")
        row["core_dynamic_mw"] = entry.get("core_dynamic_mw", "")
        if entry:
            matched += 1
        rows.append(row)

with open(output_csv, "w", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(rows)

print(f"Matched {matched}/{len(rows)} rows. Output: {output_csv}")
