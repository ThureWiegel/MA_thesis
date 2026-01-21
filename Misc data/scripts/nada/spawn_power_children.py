import argparse
import json
import os
from datetime import datetime
from pathlib import Path

import pytz
import yaml
from natsort import natsorted

from build.hardware_session import NADA_TO_RESOURCE_NAME


class LiteralStr(str):
    pass


def literal_presenter(dumper, data):
    return dumper.represent_scalar("tag:yaml.org,2002:str", data, style=">")


yaml.add_representer(LiteralStr, literal_presenter)


def split_list(lst, n):
    k, m = divmod(len(lst), n)
    return [lst[i * k + min(i, m) : (i + 1) * k + min(i + 1, m)] for i in range(n)]


def generate_synthesis_pipeline(later: bool = False):

    # read configuration from model_params.json
    config_path = Path(__file__).parent.parent.joinpath(
        "misc", "arria", "model_params.json"
    )

    # Calculate delay rules if --later is specified
    delay_rules = {}
    if later == "later":
        start_min, start_max = 20, 6
        t = datetime.now().astimezone(pytz.timezone("Europe/Berlin"))
        if t.hour < start_min and t.hour >= start_max:
            delay = 60 * start_min - (60 * t.hour + t.minute)
            delay_rules = {"when": "delayed", "start_in": f"{delay} minutes"}

    pipeline: dict[str, object] = {"include": [{"local": "ci/default.yml"}]}
    try:
        with open(config_path, "r") as f:
            params = json.load(f)

            output_dir = Path(__file__).parent.parent.joinpath("ci")
            output_dir.mkdir(exist_ok=True)

            for model in params["models"]:
                name = model["name"]
                modelName = name

                configs = next(os.walk(f"rtl/{modelName}"))[1]  # config1 etc.

                # Limit number of batches to stay under Gitlabs 50 job limit
                max_batches = 40  # Leave some room for other jobs
                num_batches = min(len(configs), max_batches)

                print(f"Total configs: {len(configs)}, Creating {num_batches} batches")

                batched_configs = split_list(configs, num_batches)

                synthesis_jobs = []

                base_template_name = f".{name.lower()}-synth-base"
                synth_rules = [{"when": "always"}]
                if delay_rules:
                    synth_rules = [delay_rules]

                pipeline[base_template_name] = {
                    "stage": "deploy",
                    "extends": ".default",
                    "image": "$SYNTH_IMAGE",
                    "rules": synth_rules,
                    "artifacts": {"reports": {"dotenv": ["st_artifact.env"]}},
                    "tags": ["esg", "docker", "lightweight"],
                    "variables": {
                        "ST_ARTIFACT_PATH": f"results/{name}/",
                    },
                    "needs": [
                        {"pipeline": "$PARENT_PIPELINE_ID", "job": "power_measurement"}
                    ],
                    "script": [
                        f"mkdir -p results/{name}/",
                        f'echo "Processing batch $BATCH_NUM for {name}"',
                        f'echo "Configs in this batch: $BATCH_CONFIGS"',
                        'echo "$PWD"',
                        "ls",
                        # Process multiple configs in one job
                        "for config in $BATCH_CONFIGS; do",
                        f'  echo "Starting synthesis for {name}-config-$config"',
                        f"  mkdir -p results/{name}/config-$config/output_files/",
                        f"  cd rtl/{modelName}/config-$config/",
                        "  quartus_sh --flow compile PowerMeasurementArria.qpf",
                        "  ls output_files/",
                        # "  uv run --locked check_timing PowerMeasurementArria.qpf",
                        "  cd $CI_PROJECT_DIR",
                        f"  cp rtl/{modelName}/config-$config/output_files/*.sof results/{name}/config-$config/ 2>/dev/null || true",
                        f"  ls -la results/{name}/config-$config/",
                        f'  echo "Completed synthesis for {name}-config-$config"',
                        "done",
                    ],
                    "timeout": "24h",
                }

                # Create synthesis jobs (one per batch, each processing multiple configs)
                for index, config_batch in enumerate(natsorted(batched_configs)):
                    print(f"Batch {index}: {config_batch}")

                    job_name = f"{name}-{index}-synth"
                    synthesis_jobs.append(job_name)

                    # Convert config names to just numbers for the batch
                    config_nums = [
                        config.replace("config-", "") if "config-" in config else config
                        for config in config_batch
                    ]

                    pipeline[job_name] = {
                        "extends": base_template_name,
                        "variables": {
                            "BATCH_NUM": index,
                            "BATCH_CONFIGS": " ".join(
                                config_nums
                            ),
                        },
                    }

                # Create single hardware test job that depends on all synthesis jobs
                all_configs = [config for batch in batched_configs for config in batch]

                # Single hardware test script that processes all configs at once
                hwtest_script = [
                    f"echo 'Processing hardware tests for all configs of {name}'",
                    f"echo 'Total batches: {len(batched_configs)}'",
                    f"echo 'Total configs: {len(all_configs)}'",
                    f"ls -la results/{name}/",
                    # Single call to hardware test script with all configs
                    f"uv run --locked python -m scripts.layer_hardware_test --results_path results/{name}/ --model {name} --project $CI_PROJECT_ID --pipeline $CI_PIPELINE_ID",
                    f"echo 'Completed all hardware tests for {name}'",
                ]

                TAGS = "measuring_good" if model["device"] == "arria10gx1150" else ""

                # Create single hardware test job
                pipeline[f"{name}-hwtest"] = {
                    "stage": ".post",
                    "extends": ".default",
                    "image": None,
                    "rules": [{"when": "always"}],
                    "tags": ["hwtest-custom", "esg"],
                    "needs": [
                        {"job": job_name, "artifacts": True}
                        for job_name in synthesis_jobs
                    ],
                    "artifacts": {
                        "reports": {"dotenv": "st_artifact.env"},
                    },
                    "variables": {
                        "CI_REQUEST": LiteralStr(
                            f"fpgas:\n  - type: {NADA_TO_RESOURCE_NAME[model['device']]}\n    tags:\n      - {TAGS}\nnetwork_devices:\n  - type: network\n    tags:\n      - roce_works"
                        ),
                        "ST_ARTIFACT_PATH": f"results/{name}/",
                    },
                    "script": hwtest_script,
                    "timeout": "24h",
                }

        output_path = output_dir.joinpath("child-pipeline.yml")
        with open(output_path, "w") as f:
            yaml.dump(pipeline, f, sort_keys=False, default_flow_style=False)

        print(f"Generated child pipeline at: {output_path}")

    except FileNotFoundError as e:
        print(f"Error: Required file not found - {e}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--time", type=str)
    args = parser.parse_args()

    generate_synthesis_pipeline(later=args.time)

# synthesis artifact output per batch
"""
results/
└── {modelName}/                                # e.g., LayerTest1/
    ├── config0/
    │   └── PowerMeasurementArria.sof           # FPGA bitstream file only
    ├── config1/
    │   └── PowerMeasurementArria.sof           # FPGA bitstream file only
    └── config2/
        └── PowerMeasurementArria.sof           # FPGA bitstream file only
"""

# hwtest artifact output
"""
results/
└── {modelName}/                                # e.g., LayerTest1/
    ├── LayerTest1_config0_measurements.json    # Generated by hwtest
    ├── LayerTest1_config1_measurements.json    # Generated by hwtest
    └── LayerTest1_config2_measurements.json    # Generated by hwtest
"""
