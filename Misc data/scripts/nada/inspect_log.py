# PYTHON_ARGCOMPLETE_OK
import argparse
import json
from typing import Any, cast

import argcomplete

parser = argparse.ArgumentParser("Load log file for debugging")
info_arg = parser.add_argument("logfile")
parser.add_argument("-t", "--with-timestamp", action="store_true")
cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
    "json", directories=False
)
args = parser.parse_args()

with open(args.logfile) as f:
    log = [json.loads(l) for l in f]

for record in log:
    if args.with_timestamp:
        print("{:<18}".format(record["created"]), end=": ")
    print(record["msg"] % record["args"])
