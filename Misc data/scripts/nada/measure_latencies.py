import asyncio
import json
import traceback
from math import prod

import numpy as np
from udp_stack.esg_monitor import MonitorSignal, MonitorValue

from nada.client import get_graph_instance
from nada.graph_instance import TestParameters
from nada.layer import HyperParameters
from nada.monitor import get_monitor
from nada.np_utils import InfiniteTolerance
from nada.reference import ModelReference


def get_element(values: MonitorValue | list[MonitorValue], name: str) -> MonitorValue:
    if not isinstance(values, list):
        values = [values]
    for value in values:
        for el in value["elements"]:
            if el["name"] == name:
                return el
    raise Exception(f'Element "{name}" not found')


def get_history(
    values: MonitorValue | list[MonitorValue], name: str, index: int
) -> MonitorValue:
    addr = get_element(values, f"{name}_addr")
    mem = get_element(values, f"{name}_mem")
    return mem["elements"][(addr["value"] - index - 1) % len(mem["elements"])]


async def run_test(
    p: TestParameters,
) -> None:
    reference = ModelReference(p.access.graph)
    reference.param_init(p.r)

    await p.access.params_update(HyperParameters(0, (0, 0), 0, 0))
    await p.access.write_params(reference.params())
    for n in p.num_framess:
        lefts = [
            [p.r.randn(*port.shape).astype(np.float32) for port in p.access.graph.lefts]
            for _ in range(n)
        ]
        rightgs = [
            [
                p.r.randn(*port.shape).astype(np.float32)
                for port in p.access.graph.rights
            ]
            for _ in range(n)
        ]

        reference.param_update(p.hyper)
        await p.access.push_data(lefts, rightgs)
        await p.access.start()
        await p.access.wait_batch_done()


async def main():
    latencies = []

    async with get_graph_instance(1, 1) as instance:
        frame_size = int(
            prod(instance.graph.layer_by_name("layer_Probe").left_shapes[-1])
        )

        for log_batch_size in range(8):
            batch_size = 2**log_batch_size
            print(f"Batch size {batch_size}...")
            test_params = TestParameters(
                [batch_size],
                HyperParameters(
                    0,
                    (1, 1e10),
                    1,
                    1e10,
                ),
                InfiniteTolerance(),
                instance,
                np.random.RandomState(),
                stop_after_params=False,
                check_params=False,
            )
            await run_test(test_params)

            signals: list[MonitorSignal] = (await get_monitor([0]))[0]
            probe_a = [
                sig["info"]
                for sig in signals
                if sig["path"][-1].endswith("layer_Probe")
            ]
            probe_b = [
                sig["info"]
                for sig in signals
                if sig["path"][-1].endswith("layer_Probe_0")
            ]

            latencies.append(
                {
                    "batch_size": batch_size,
                    "start_forward": get_history(probe_b, "frame_start_forward", 0)[
                        "value"
                    ]
                    - get_history(probe_a, "frame_start_forward", 0)["value"],
                    "done_forward": get_history(probe_b, "frame_done_forward", 0)[
                        "value"
                    ]
                    - get_history(probe_a, "frame_done_forward", 0)["value"],
                    "start_backward": get_history(probe_a, "frame_start_backward", 0)[
                        "value"
                    ]
                    - get_history(probe_b, "frame_start_backward", 0)["value"],
                    "done_backward": get_history(probe_a, "frame_done_backward", 0)[
                        "value"
                    ]
                    - get_history(probe_b, "frame_done_backward", 0)["value"],
                }
            )

    try:
        with open("latencies.json", "r") as f:
            old_latencies = json.load(f)
        assert isinstance(old_latencies, dict)
    except Exception:
        traceback.print_exc()
        old_latencies = {}
    old_latencies[str(frame_size)] = latencies
    with open("latencies.json", "w") as f:
        json.dump(old_latencies, f)


if __name__ == "__main__":
    asyncio.run(main())
