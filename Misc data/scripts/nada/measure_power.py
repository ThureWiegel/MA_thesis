import asyncio
import json
import os
import random
import subprocess
import time

# import argparse
from logging import getLogger
from threading import Thread
from typing import cast

import paho.mqtt.client as mqtt
from epg import CIResources

logger = getLogger("scripts.measure_power")


# def power_log_filename():
#     return f"log-{args.name}.json"


class PowerMonitor:
    def __init__(
        self,
        relevant_topics,
        log_file,
        broker="naaserver.esg",
        topic_pattern="devices/+/data/+",
    ):
        self.relevant_topics = relevant_topics
        self.broker = broker
        self.topic_pattern = topic_pattern
        self.log_file = log_file
        self.seen_flags = {topic: False for topic in relevant_topics}
        self.stop_event = asyncio.Event()
        self._mqtt_thread = None
        self.dict = {}

    def on_connect(self, client, userdata, flags, rc, properties=None):
        print("Connected with result code", rc)
        client.subscribe(self.topic_pattern)

    def on_message(self, client, userdata, msg):
        topic = msg.topic
        # filter relevant topics
        if not any(key in topic for key in self.relevant_topics):
            return

        # filter useless voltage rails
        if any(key in topic for key in ["1V1", "1V2", "3V3", "Core", "0V9", "1V8"]):
            return

        for key in self.relevant_topics:
            if key in topic:
                self.seen_flags[key] = True
                if topic not in self.dict:
                    self.dict[topic] = []
                break

        payload = json.loads(msg.payload.decode("utf-8"))
        self.dict[topic].append(payload)

    def _mqtt_loop(self):
        self.client = mqtt.Client(
            client_id=f"power_logger_{random.randint(0, 10000)}",
            clean_session=False,
            callback_api_version=mqtt.CallbackAPIVersion.VERSION2,
        )
        self.client.on_connect = self.on_connect
        self.client.on_message = self.on_message

        self.client.connect(self.broker, 1883, 60)
        self.client.loop_start()

    async def start(self):
        self._mqtt_thread = Thread(target=self._mqtt_loop)
        self._mqtt_thread.start()

        try:
            await self.stop_event.wait()
        finally:
            if "stats" not in self.dict:
                self.dict["stats"] = {}
            self.dict["stats"]["topics"] = self.relevant_topics
            with open(self.log_file, "w") as f:
                f.write(json.dumps(self.dict))

            self.client.loop_stop()
            self.client.disconnect()
            self._mqtt_thread.join()
            self._print_summary()

    async def all_topics_published_once(self):
        t_start = time.time()
        kill_cnt = 0
        last_killed = time.time()
        msg = f"Waiting for {"; ".join([topic for topic, seen in self.seen_flags.items() if not seen])}"
        while not all(self.seen_flags.values()):
            if f"Waiting for {"; ".join([topic for topic, seen in self.seen_flags.items() if not seen])}" != msg:
                msg = f"Waiting for {"; ".join([topic for topic, seen in self.seen_flags.items() if not seen])}"
                print(msg)
            await asyncio.sleep(1)
            if time.time() - last_killed > 10 and kill_cnt < 10:
                print("\tAttempting to kill measurement-client service")
                subprocess.run("ssh fpga01.esg sudo systemctl kill measurement-client.service -s SIGKILL", shell=True)
                kill_cnt += 1
                last_killed = time.time()
                print(f"\tKilled measurement-client {kill_cnt} times.")
        print(f"All topics published once. Took {time.time() - t_start} seconds.")

    def stop(self):
        self.stop_event.set()

    def _print_summary(self):
        msg = [f"Written to: {self.log_file}"]
        msg = msg + ["Topic match summary:"]
        for topic, seen in self.seen_flags.items():
            msg = msg + [f" - {topic}: {'✅ seen' if seen else '❌ NOT seen'}"]

        if all(self.seen_flags.values()):
            msg = msg + ["🎉 All relevant topics were matched at least once."]
            print("\n".join(msg))
        else:
            msg = msg + ["⚠️ Some relevant topics were never seen!"]
            print("\n".join(msg))


# async def measure_power(relevant_topics):
#     monitor = PowerMonitor(relevant_topics)
#     await monitor.start()
#     return monitor


def get_topics() -> list[str]:
    # base_topics = ["fpga03", "100G"]

    topics = []
    if "FPGA_CONFIGURATION" in os.environ:
        fpga_configuration = cast(
            CIResources, json.loads(os.environ["FPGA_CONFIGURATION"])
        )
        topics = [f["mnemonic"] for f in fpga_configuration["fpgas"]]
    # topics = base_topics + topics
    return topics


async def main():
    topics = get_topics()
    monitor = PowerMonitor(topics, "log-power.json")

    # Run in background
    task = asyncio.create_task(monitor.start())

    await monitor.all_topics_published_once()
    # Wait some time or until another condition is met
    await asyncio.sleep(2)

    # Stop the monitor
    monitor.stop()
    await task  # Wait for clean shutdown


if __name__ == "__main__":
    asyncio.run(main())
