import argparse
import glob
import json


def main():
    parser = argparse.ArgumentParser(description="Process collected artifacts")
    parser.add_argument("--path", type=str, required=True, help="Path to the collected artifacts directory")
    args = parser.parse_args()

    # Load the collected artifacts
    artifact_files = glob.glob(f"{args.path}/*.json")
    artifacts = {}
    for artifact_file in artifact_files:
        with open(artifact_file, "r") as f:
            artifacts.update(json.load(f))
    print("Loaded artifacts:", artifacts)


if __name__ == "__main__":
    main()
