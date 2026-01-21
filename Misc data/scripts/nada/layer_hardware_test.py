import argparse
import asyncio
import json
import os
import secrets
import subprocess
import time
from pathlib import Path
from typing import cast

from cci_stubs.power_measurement import PowerMeasurement
from scripts.measure_power import PowerMonitor, get_topics
from udp_stack.cci_bridge import bus_interface  # type: ignore
from udp_stack.cci_bridge.utils import get_fpgas  # type: ignore

# randSeed = 1682982090
randSeed = secrets.randbits(32)
print(f"seed: {randSeed}")

parser = argparse.ArgumentParser(description="Measure power consumption of FPGA devices")
parser.add_argument("--results_path", type=str, help="Path to the results directory")               # results/LayerTest1/
parser.add_argument("--model", type=str, default="power", help="Name of the layer")                 # LayerTest1
parser.add_argument("--project", type=int, default=7, help="GitLab project ID")
parser.add_argument("--pipeline", type=int, help="Pipeline ID to download artifacts from")

args = parser.parse_args()

with open(f"{Path(__file__).parent.parent}/misc/arria/model_params.json") as f:
    model_params = json.load(f)
    for model in model_params["models"]:
        if model["name"] == args.model:
            timeout = model["time"]
            print(f"Timeout set to {timeout} seconds for model {args.model}")
            break


async def cci_interaction():

    print("Looking for FPGA...")

    fpga = None
    max_retries = 30
    retry_count = 0

    while fpga is None and retry_count < max_retries:
        try:
            fpgas = await get_fpgas()
            if fpgas and len(fpgas) > 0:
                fpga = fpgas[0]
                print(f"Found FPGA: {fpga}")
            else:
                print(f"No FPGAs available, retrying ({retry_count + 1}/{max_retries})...")
                await asyncio.sleep(5)
                retry_count += 1

        except Exception as e:
            print(f"Error looking for FPGA: {e}, retrying ({retry_count + 1}/{max_retries})...")
            await asyncio.sleep(5)
            retry_count += 1

    if fpga is None:
        raise RuntimeError(f"Could not find FPGA after {max_retries} retries ({max_retries * 5} seconds)")

    ctrl = cast(PowerMeasurement, bus_interface.get(fpga["PowerMeasurement"]))

    print("Sending strategy, seed ...")
    await ctrl["strategy"].write(False)  # true = only mantissa
    await ctrl["seed"].push(randSeed)  # sets payload and valid, starts param generation

    print("Sending image data ... ")
    cci_Start = time.time()
    await ctrl["start"].push(True)  # start processing image data

    print("Waiting for hardware test to complete ...")
    print(f"Start time: {cci_Start}")

    max_wait_time = timeout + 30
    check_interval = 2.0

    while True:
        elapsed = time.time() - cci_Start

        try:
            finished = await asyncio.wait_for(ctrl["finished"].pop(), timeout=check_interval)
            if finished:
                print(f"Hardware test finish signal set: {elapsed:.1f}s")
                break
        except asyncio.TimeoutError:
            if elapsed % 2 == 0:
                print(f"Still waiting... elapsed: {elapsed:.1f}s")

        # overall timeout
        if elapsed > max_wait_time:
            print(f"Hardware test timed out after {elapsed:.1f}s (expected: {timeout}s)")
            break

        await asyncio.sleep(0.1)

baseline = 60


async def async_main(args, configs):
    topics = get_topics()

    subprocess.run("sudo setcap cap_net_raw+ep $(realpath $(poetry run which python))", shell=True, check=True)

    config_counter = 0
    flash_retries = 3

    for config in configs:
        print(f"\n=== Testing configuration: {config} ===")

        # Create separate PowerMonitor for each config
        monitor = PowerMonitor(topics, f"{args.results_path}/{args.model}_{config}_measurements.json")

        # Retry flashing with exponential backoff
        flashed = False
        for attempt in range(flash_retries):
            try:
                if attempt > 0:
                    wait_time = 10 * (2 ** (attempt - 1))
                    print(f"Retrying flash attempt {attempt + 1}/{flash_retries} after {wait_time}s delay...")
                    await asyncio.sleep(wait_time)
                
                subprocess.run(f"poetry run flash_fpga {args.results_path}/{config}/PowerMeasurementArria.sof",
                               shell=True, check=True, timeout=300)
                flashed = True
                break
            except subprocess.CalledProcessError as e:
                print(f"Flash attempt {attempt + 1} failed for config {config}: {e}")
                if attempt == flash_retries - 1:
                    print(f"Failed to flash FPGA for config {config} after {flash_retries} attempts")
            except subprocess.TimeoutExpired:
                print(f"Flash attempt {attempt + 1} timed out for config {config}")
                if attempt == flash_retries - 1:
                    print(f"FPGA flashing timed out for config {config} after {flash_retries} attempts")
        
        if not flashed:
            print(f"Skipping config {config} due to flash failure")
            continue

        print("Waiting for FPGA to heat up ...")
        # wait for FPGA to heat up after flashing, first time 2.5min, subsequent tests 90s
        await asyncio.sleep(150 if config_counter == 0 else 90)
        print("Getting baseline measurements  ...")
        task = asyncio.create_task(monitor.start())
        await asyncio.sleep(baseline)
        print("Starting power measurement ...")

        try:
            await cci_interaction()
            print("Hardware test finished, waiting for remaining measurements ...")
        except (RuntimeError, AssertionError) as e:
            print(f"Failed to complete hardware test for config {config}: {e}")
            print("Stopping measurements and continuing to next config...")
        finally:
            monitor.stop()
            print("Power measurement completed.")
            await task
            config_counter += 1


def main():
    # get configs from file
    configs = next(os.walk(f"{args.results_path}"))[1]

    print(f"{len(configs)} configurations found: {configs}")

    # run hardware tests using cci
    asyncio.run(async_main(args, configs))


if __name__ == "__main__":
    main()


'''
f"sudo setcap cap_net_raw+ep $(realpath $(poetry run which python))",
f"poetry run flash_fpga results/{modelName}/PowerMeasurementArria.sof",
f"poetry run nada hardware-test -b $((1<<13))"
'''
