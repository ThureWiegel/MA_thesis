import argparse
import importlib
import pickle
from pathlib import Path
from typing import Any, cast

import argcomplete

from nada.train import TrainingState


def torch_dse(info_json_path: Path, params_module: Path):
    import csv
    import shutil
    import subprocess

    from scripts import modify_snapshot

    def copy_and_replace(input_file, output_file, replacements):
        # Read the content of the input file
        with open(input_file, "r") as file:
            content = file.read()

        # Replace placeholders with their corresponding values
        for placeholder, value in replacements.items():
            content = content.replace(placeholder, value)

        # Write the modified content to the output file
        with open(output_file, "w") as file:
            file.write(content)

    def import_params(file_path):
        assert (
            file_path := (Path(__file__).parent / file_path.name)
        ).is_file(), f"Error: {file_path} does not exist in the current directory."

        module = importlib.import_module(file_path.stem)

        return {
            "afwd_abwd_pairs": module.afwd_abwd_pairs,
            "learning_rates": module.learning_rates,
            "momentums": module.momentums,
            "weight_decays": module.weight_decays,
        }

    params = import_params(params_module)

    # # Setup base state
    NAME = f"{info_json_path.stem}_{params_module.stem}"
    DSE_ROOT_DIR = Path("scripts/dse")
    DSE_BASE_DIR = DSE_ROOT_DIR / info_json_path.stem
    BASE_SNAPSHOT_DIR = DSE_BASE_DIR / "snapshot"
    DSE_DIR = DSE_BASE_DIR / NAME

    # Create the folder
    DSE_DIR.mkdir(exist_ok=True, parents=True)
    # and copy
    shutil.copy(info_json_path, DSE_BASE_DIR)

    command = [
        "nada",
        "train-setup-imagenet",
        DSE_BASE_DIR / f"{info_json_path.stem}.json",
        BASE_SNAPSHOT_DIR,
        "-l",
        "0.05",
        "-m",
        "0.9",
        "-s",
        "cosine",
        "150",
        "0",
        "--pytorch-init",
        "-b",
        "256",
        "--weight-decay",
        "4e-5",
    ]

    result = subprocess.run(command, capture_output=True, text=True, check=True)
    print("Output:")
    print(result.stdout)

    # Save to CSV and write scripts
    with open(DSE_DIR / "dse_variables.csv", "w", newline="") as csvfile:
        idx = 0
        csv_writer = csv.writer(csvfile)
        csv_writer.writerow(["idx", "afwd", "abwd", "lr", "m", "wd"])  # Header
        for afwd, abwd in params["afwd_abwd_pairs"]:
            for lr in params["learning_rates"]:
                for m in params["momentums"]:
                    for wd in params["weight_decays"]:
                        run_name = f"run_{idx}"

                        print("##################################################")
                        print(BASE_SNAPSHOT_DIR, DSE_DIR, run_name)
                        shutil.copytree(BASE_SNAPSHOT_DIR, DSE_DIR / run_name)
                        modify_snapshot.modify_snapshot(
                            DSE_DIR / run_name / "snapshot_0_0.pickle",
                            afwd,
                            abwd,
                            None,
                            lr,
                            m,
                            wd,
                            None,
                            None,
                            0,
                        )

                        # check
                        with open(
                            DSE_DIR / run_name / "snapshot_0_0.pickle", "rb"
                        ) as f:
                            data: TrainingState = pickle.load(f)
                            f.close()
                            print(f"base_learning_rate = {data.base_learning_rate}")
                            print(f"base_momentum      = {data.base_momentum}")
                            print(f"base_weight_decay  = {data.base_weight_decay}")
                            print(f"batch_size         = {data.batch_size}")
                            print(f"schedule           = {data.schedule}")

                        replacements = {
                            "__RUN_NAME__": run_name,
                            "__NAME__": NAME,
                        }
                        copy_and_replace(
                            DSE_ROOT_DIR / "torch_dse.sh",
                            DSE_DIR / f"{run_name}.sh",
                            replacements,
                        )

                        csv_writer.writerow(
                            [
                                idx,
                                f"{afwd:.10f}",
                                f"{abwd:.10f}",
                                f"{lr:.10f}",
                                f"{m:.10f}",
                                f"{wd:.10f}",
                            ]
                        )

                        print(f"Run {idx} created.")
                        idx += 1


def main():
    parser = argparse.ArgumentParser()
    info_arg = parser.add_argument("info", type=str)
    params_arg = parser.add_argument("params", type=str)

    cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
        "pickle", directories=False
    )
    cast(Any, params_arg).completer = argcomplete.completers.FilesCompleter(
        "py", directories=False
    )
    args = parser.parse_args()
    torch_dse(Path(args.info), Path(args.params))


if __name__ == "__main__":
    main()
