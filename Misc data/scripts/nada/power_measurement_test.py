import asyncio
import secrets
import time
from typing import cast

from cci_stubs.power_measurement import PowerMeasurement
from udp_stack.cci_bridge import bus_interface  # type: ignore
from udp_stack.cci_bridge.utils import get_fpgas  # type: ignore

# randSeed = 1682982090
randSeed = secrets.randbits(32)
print(f"seed: {randSeed}")


async def cci_interaction():
    print("sending data...")
    fpga = (await get_fpgas())[0]
    ctrl = cast(PowerMeasurement, bus_interface.get(fpga["PowerMeasurement"]))
    await ctrl["strategy"].write(False)
    await ctrl["seed"].push(randSeed)
    await asyncio.sleep(5)

    await ctrl["start"].push(True)
    cci_Start = time.time()

    timeout = 60

    max_wait_time = timeout + 30
    check_interval = 2.0

    while True:
        elapsed = time.time() - cci_Start

        try:
            finished = await asyncio.wait_for(ctrl["finished"].pop(), timeout=check_interval)
            if finished:
                print(f"Hardware test completed in {elapsed:.1f}s")
                break
        except asyncio.TimeoutError:
            if elapsed % 10 < check_interval:
                print(f"Still waiting... elapsed: {elapsed:.1f}s")

        # overall timeout
        if elapsed > max_wait_time:
            print(f"Hardware test timed out after {elapsed:.1f}s (expected: {timeout}s)")
            break

        await asyncio.sleep(0.1)

    # after finished
    await asyncio.sleep(5)


async def main():
    await asyncio.gather(cci_interaction())

if __name__ == "__main__":
    asyncio.run(main())
