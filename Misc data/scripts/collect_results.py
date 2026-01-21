import argparse
import asyncio
import glob
import json
import os
import pathlib
from pathlib import Path

import numpy as np
import pandas as pd
import requests
from dotenv import load_dotenv
from epg.artifact_helper import download_artifact
from epg.gitlab_api import GitlabApi
from scipy.ndimage import uniform_filter1d

URL = "https://gitlab-ee.fe.hhi.de/api/v4"
DEST = pathlib.Path(os.path.dirname(__file__)).parent.joinpath("results")

baseline = 55


def process_file(json_file, results_dir, configuration):

    print(f"\nProcessing: {json_file}")

    filename = os.path.basename(json_file)
    base_name = filename.replace('_measurements.json', '')

    model = configuration
    config = base_name.replace(configuration + '_', '')

    with open(json_file, 'r') as f:
        data = json.load(f)

    mnemonic = data['stats']['topics'][-1]
    print(f"Mnemonic: {mnemonic}")

    device_data = None
    device_key = None

    for key, measurements in data.items():
        if key != 'stats' and mnemonic.lower() in key.lower():
            device_data = measurements
            device_key = key
            break

    if device_data is None:
        print(f"No device data found for topic: {mnemonic}")
        print("Available device keys:")
        for key in data.keys():
            if key != 'stats':
                print(f"  - {key}")
        return 0, None, None, None
    else:
        print(f"Found data for: {device_key}")

        p_values = [measurement['p'] for measurement in device_data]
        timestamps = [measurement['t'] for measurement in device_data]

        start_time = min(timestamps)
        relative_times = [(t - start_time) for t in timestamps]

        def moving_average_segment(data, window_size):
            if len(data) < window_size:
                window_size = max(3, len(data) // 3)
            return uniform_filter1d(data, size=window_size)

        # Split data into segments at baseline mark
        before_60s_idx = [i for i, t in enumerate(relative_times) if t < baseline]
        after_60s_idx = [i for i, t in enumerate(relative_times) if t >= baseline]

        p_smoothed = np.array(p_values)

        before_values = [p_values[i] for i in before_60s_idx]
        window_size_before = min(50, max(10, len(before_values) // 20))
        smoothed_before = moving_average_segment(before_values, window_size_before)

        for i, idx in enumerate(before_60s_idx):
            p_smoothed[idx] = smoothed_before[i]

        after_values = [p_values[i] for i in after_60s_idx]
        window_size_after = min(100, max(10, len(after_values) // 20))
        smoothed_after = moving_average_segment(after_values, window_size_after)

        for i, idx in enumerate(after_60s_idx):
            p_smoothed[idx] = smoothed_after[i]

        framed_data = {
            "timestamps": relative_times,
            "smoothed_p_values": p_smoothed
        }

        df = pd.DataFrame(framed_data)
        os.makedirs(f'{results_dir}/csv', exist_ok=True)
        df.to_csv(f"{results_dir}/csv/{base_name}-smoothed.csv", sep=',', encoding='utf-8', index_label='index')

        generics = get_generics(model, config)
        # generics = get_generics("Device1", config)
        # generics = {}

        # Plotting
        # fig, ax = plt.subplots(1, 1, figsize=(14, 6))

        # ax.plot(relative_times, p_values, 'lightgray', alpha=0.3,
        #         linewidth=0.5, label='Original')
        # ax.plot(relative_times, p_smoothed, 'darkgreen', linewidth=0.8,
        #         label='Segmented Smoothed')

        # # Add vertical lines to show segments
        # ax.axvline(x=baseline, color='red', linestyle='--', linewidth=1.5,
        #            alpha=0.8, label='HW Test Start')
        # ax.axvline(x=baseline + 60, color='red', linestyle='--', linewidth=1.5,
        #            alpha=0.8, label='HW Test End')

        # ax.set_xlabel('Time (seconds from start)', fontsize=12)
        # ax.set_ylabel('Power (p) values [W]', fontsize=12)
        # ax.set_title(f'Power Values - {base_name}, cpf: {cpf}',
        #              fontsize=14, fontweight='bold')
        # ax.legend()
        # ax.grid(True, alpha=0.3)

        # max_time = max(relative_times)
        # ax.set_xticks(np.arange(0, max_time + 5, 5))

        # plt.tight_layout()

        # Calculate averages using smoothed data
        avg_power_before_60s = None
        avg_power_after_60s = None

        if before_60s_idx:
            before_60s_values = [p_smoothed[i] for i in before_60s_idx]
            avg_power_before_60s = np.mean(before_60s_values)
            print(f"Average idle power (0-{baseline}s, smoothed): {avg_power_before_60s:.2f} W")
        else:
            print(f"No data points found before {baseline}s")

        if after_60s_idx:
            after_60s_values = [p_smoothed[i] for i in after_60s_idx]
            avg_power_after_60s = np.mean(after_60s_values)
            print(f"Average power during test ({baseline}s+, smoothed): {avg_power_after_60s:.2f} W")
        else:
            print(f"No data points found after {baseline}s")

        if avg_power_after_60s is not None and avg_power_before_60s is not None:
            print(f"Difference: {avg_power_after_60s - avg_power_before_60s:.2f} W")
        else:
            print("Difference: N/A (missing data)")

        return {
            "device": mnemonic,
            "model": model,
            "configuration": config,
            "idle_power": avg_power_before_60s,
            "test_power": avg_power_after_60s,
            "power_increase": (avg_power_after_60s - avg_power_before_60s) if avg_power_before_60s is not None and avg_power_after_60s is not None else None,
        } | generics


# collect artifacts of power_measurement job (generics)
def collect_generics(args: argparse.Namespace, parent_jobs: requests.Response, gitlab_token: str):
    pmID = [job["id"] for job in parent_jobs.json() if job['name'] == 'power_measurement' and job["status"] == "success"]
    if not pmID:
        print("No power_measurement job found")
        return

    print(f"pmID: {pmID[0]}")

    try:
        dir = asyncio.run(download_artifacts(args, "power_measurement", gitlab_token, pmID))
        if dir:
            print(f"Artifacts downloaded to: {os.path.abspath(dir)}")
        else:
            print("Failed to download power_measurement artifacts")
    except Exception as e:
        print(f"Error downloading power_measurement artifacts: {e}")


# collect hwtest artifacts
def collect_children(args: argparse.Namespace, child_jobs: requests.Response, gitlab_token: str):
    hwtest_jobs = [job for job in child_jobs.json() if "hwtest" in job["name"] and job["status"] == "success"]

    if not hwtest_jobs:
        print("No hwtest jobs found")
        return

    successful_downloads = 0
    total_jobs = len(hwtest_jobs)

    for job in hwtest_jobs:
        try:
            dir = asyncio.run(download_artifacts(args, job["name"], gitlab_token, [job["id"]]))
            if dir:
                print(f"Artifacts downloaded to: {os.path.abspath(dir)}")
                successful_downloads += 1
            else:
                print(f"Failed to download artifacts for {job['name']}")
        except Exception as e:
            print(f"Error downloading artifacts for {job['name']}: {e}")

    print(f"Successfully downloaded {successful_downloads}/{total_jobs} hwtest artifacts")


def get_parent_pipeline_id(variables_response: requests.Response):
    for var in variables_response.json():
        if var.get("key") == "PARENT_PIPELINE_ID":
            return var.get("value")


async def download_artifacts(args: argparse.Namespace, name, token, pmID):
    gitlab_api = None
    try:
        gitlab_api = GitlabApi(URL, token)
        dir = await download_artifact(args.project, name, pmID[0], gitlab_api, 6, False, str(DEST), True)
        return dir
    except Exception as e:
        print(f"Failed to download artifacts for {name} (job ID: {pmID[0]}): {e}")
        return None
    finally:
        # Manually close the session
        if gitlab_api:
            await gitlab_api.session.close()


def get_generics(model: str, config: str):
    with open(f"{DEST}/rtl/generics_output.json", "r") as f:
        generics = json.load(f)
        return {
            "cpf": generics[model][config]["properties"]["cpf"],
            "leftChannelPar": generics[model][config]["leftChannelPar"],
            "rightChannelPar": generics[model][config]["rightChannelPar"],
            "spatialPar": generics[model][config]["spatialPar"],
            "replication": generics[model][config]["replication"],
            "leftShapes": generics[model][config]["properties"]["leftShapes"][0],
            "rightShapes": generics[model][config]["properties"]["rightShapes"][0],
            "multipumping": generics[model][config]["properties"]["useMultipumping"],
            "inferenceOnly": generics[model][config]["properties"]["inferenceOnly"],
        }


def main():
    parser = argparse.ArgumentParser(description="Download and process measurement artifacts")
    parser.add_argument("-s", action="store_true", default=False, help="skips data downloading")
    parser.add_argument("--project", "-p", type=int, required=True,
                        help="Project ID")
    parser.add_argument("--pipeline", "-l", type=int, required=True,
                        help="Child Pipeline ID")
    args = parser.parse_args()

    load_dotenv(Path.joinpath(Path.home(), ".gitlab-artifact-helper.env"))
    gitlab_token = os.getenv("GITLAB_ACCESS_TOKEN")

    if gitlab_token is None:
        raise RuntimeError(
            "To access the project's registry, we need the name of your personal access token as well."
            + "\n Write it into `~/.gitlab-artifact-helper.env` as `GITLAB_ACCESS_TOKEN_NAME=<token name>`.",
        )

    child_jobs = requests.get(f"{URL}/projects/{args.project}/pipelines/{args.pipeline}/jobs", headers={"PRIVATE-TOKEN": gitlab_token})
    variables = requests.get(f"{URL}/projects/{args.project}/pipelines/{args.pipeline}/variables", headers={"PRIVATE-TOKEN": gitlab_token})

    parent_id = get_parent_pipeline_id(variables)
    parent_jobs = requests.get(f"{URL}/projects/{args.project}/pipelines/{parent_id}/jobs", headers={"PRIVATE-TOKEN": gitlab_token})

    message = "\nSkipping data download"
    if not args.s:
        collect_generics(args, parent_jobs, gitlab_token)
        collect_children(args, child_jobs, gitlab_token)
        message = "\nData download complete"
    print(message)

    results_df = []

    configurations = next(os.walk('./results/results'))[1]
    print(configurations)

    for configuration in configurations:
        json_files = glob.glob(f'{DEST}/results/{configuration}/*_measurements.json')
        # print(f"\nFound {len(json_files)} measurement files for configuration {configuration}:")

        for file in json_files:
            print(f"  - {file}")

        # Process each JSON file
        for file in json_files:
            results_df.append(process_file(file, DEST, configuration))

    df = pd.DataFrame(results_df)
    df["dsp"] = df["leftChannelPar"] * df["rightChannelPar"] * df["spatialPar"] * df.apply(lambda x: 3 if not x["inferenceOnly"] else 1, axis=1)
    df.to_csv(f"{DEST}/csv/summary_power_results.csv", sep=',', encoding='utf-8', index=False)


if __name__ == "__main__":
    main()
