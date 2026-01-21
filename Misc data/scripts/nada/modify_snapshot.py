# PYTHON_ARGCOMPLETE_OK
import argparse
import pickle
from logging import debug
from pathlib import Path
from typing import Any, Optional, cast

import argcomplete

from nada.logging import setup
from nada.misc import modify_dropout, modify_online_norm
from nada.train import CosineAnnealingSchedule, SteppedSchedule, TrainingState
from nada.train_setup_command import parse_scheduler_args


def main():
    parser = argparse.ArgumentParser("Load log file for debugging")
    parser.add_argument("-v", "--verbose", action="count", default=0)
    parser.add_argument(
        "--afwd", type=float, default=None, help="Online Normalization afwd"
    )
    parser.add_argument(
        "--abwd", type=float, default=None, help="Online Normalization abwd"
    )
    parser.add_argument(
        "--dropout-probability", type=float, default=None, help="Dropout probability"
    )
    parser.add_argument(
        "--base-learning-rate", type=float, default=None, help="Learning rate"
    )
    parser.add_argument(
        "--base-momentum", type=float, default=None, help="Base momentum"
    )
    parser.add_argument(
        "--base-weight-decay", type=float, default=None, help="Base weight decay"
    )
    parser.add_argument("--batch-size", type=int, default=None, help="Batch size")
    parser.add_argument(
        "--scheduler",
        nargs="+",
        default=None,
        type=str,
        help="Scheduler settings: 'stepped' or 'cosine' followed by scheduler specific values. SteppedSchedule(STEP_EPOCH, STEP_RATIO) or CosineAnnealingSchedule(STEP_EPOCH, MIN_LEARNING_RATE)",
    )
    info_arg = parser.add_argument("snapshot", type=str)

    cast(Any, info_arg).completer = argcomplete.completers.FilesCompleter(
        "pickle", directories=False
    )
    args = parser.parse_args()

    modify_snapshot(
        args.snapshot,
        args.afwd,
        args.abwd,
        args.dropout_probability,
        args.base_learning_rate,
        args.base_momentum,
        args.base_weight_decay,
        args.batch_size,
        args.scheduler,
        args.verbose,
    )


def modify_snapshot(
    snapshot: Path,
    afwd: Optional[float] = None,
    abwd: Optional[float] = None,
    dropout_probability: Optional[float] = None,
    base_learning_rate: Optional[float] = None,
    base_momentum: Optional[float] = None,
    base_weight_decay: Optional[float] = None,
    batch_size: Optional[int] = None,
    scheduler: Optional[list[str]] = None,
    verbose: int = 0,
) -> None:
    setup(verbose, f"modify_snapshot")
    with open(snapshot, "rb") as f:
        data: TrainingState = pickle.load(f)
        f.close()

    if scheduler is not None:
        scheduler_values = parse_scheduler_args(scheduler)
        if scheduler_values[0] == "stepped":
            data.schedule = SteppedSchedule(
                int(scheduler_values[1]), float(scheduler_values[2])
            )
        if scheduler_values[0] == "cosine":
            data.schedule = CosineAnnealingSchedule(
                int(scheduler_values[1]), float(scheduler_values[2])
            )
        debug(data.schedule)

    if afwd is not None or abwd is not None:
        modify_online_norm(data, afwd, abwd, None)

    if dropout_probability is not None:
        modify_dropout(data, dropout_probability)

    if base_learning_rate is not None:
        data.base_learning_rate = base_learning_rate

    if base_momentum is not None:
        data.base_momentum = base_momentum

    if base_weight_decay is not None:
        data.base_weight_decay = base_weight_decay

    if batch_size is not None:
        data.batch_size = batch_size

    with open(snapshot, "wb") as f:
        pickle.dump(data, f)
        f.close()


if __name__ == "__main__":
    main()
