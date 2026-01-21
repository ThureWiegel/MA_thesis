import asyncio

from udp_stack.cci_bridge.utils import get_fpgas


async def main():
    for fpga in await get_fpgas():
        monitor = fpga["monitor"]
        await monitor.write("resetAssert", 1)


if __name__ == "__main__":
    asyncio.run(main())
