import json
import re
import tarfile
import tempfile
import zipfile
from typing import TypedDict, cast

import requests
import urllib3
from rich.progress import track

urllib3.disable_warnings()


class File(TypedDict):
    name: str


files = cast(
    list[File],
    requests.get(
        "https://esg-storage00.fe.hhi.de/storage/",
        auth=("esg", "PQfkW2e76L0AIhuA"),
        verify=False,
    ).json(),
)
testString = "asd"
testString.startswith
summaries = [
    file
    for file in files
    if file["name"].startswith("prj_7") and file["name"].endswith("summary.json")
]


def find_result(summary):
    match = re.match(r"prj_7-job_(\d+)", summary["name"])
    assert match is not None, f"{summary['name']} " + r"prj_7-job_(\d+)"
    job_id = match.group(1)
    result = next(
        (
            file
            for file in files
            if file["name"].startswith(f"prj_7-job_{job_id}")
            and not file["name"].endswith("summary.json")
        ),
        None,
    )
    assert result is not None
    return result


auth = ("esg", "PQfkW2e76L0AIhuA")
results = [find_result(summary) for summary in summaries]
zipped = list(zip(results, summaries, strict=True))
for result, summary in track(reversed(zipped)):
    summaryJson = requests.get(
        f"https://esg-storage00.fe.hhi.de/storage/{summary['name']}",
        auth=auth,
        verify=False,
    ).json()
    if "spf" not in summaryJson:
        print(f"fetching {result['name']}")
        resultFile = requests.get(
            f"https://esg-storage00.fe.hhi.de/storage/{result['name']}",
            auth=auth,
            verify=False,
        )
        match = re.match(r"prj_7-job_(\d+)-(.*)-results\.", result["name"])
        assert match is not None
        model = match.group(2)
        spf = None
        try:
            with tempfile.NamedTemporaryFile() as fp:
                fp.write(resultFile.content)
                if result["name"].endswith("zip"):
                    with zipfile.ZipFile(fp) as tar:
                        with tempfile.TemporaryDirectory() as tmpdirname:
                            file = tar.extract(f"results/{model}.json", tmpdirname)
                            with open(file) as fp_read:
                                info = json.load(fp_read)
                                spf = info["spf"]
                else:
                    assert result["name"].endswith(".tar.gz")
                    with tarfile.open(fp.name, "r:gz") as tar:
                        with tempfile.TemporaryDirectory() as tmpdirname:
                            file = tar.extract(f"results/{model}.json", tmpdirname)
                            with open(f"{tmpdirname}/results/{model}.json") as fp_read:
                                info = json.load(fp_read)
                                spf = info["spf"]
        except Exception:
            print("failed to fetch")
        if spf is not None:
            summaryJson["spf"] = spf
            response = requests.put(
                f"https://esg-storage00.fe.hhi.de/storage/upload/{summary['name']}",
                json=summaryJson,
                auth=auth,
                verify=False,
            )
    else:
        print("no fetching")
    # print(result, summary, summaryJson["spf"] if "spf" in summaryJson else "no spf")
