import argparse
import copy
import json
import os
import time
from pathlib import Path
from typing import Generator

from jpype import JClass  # type: ignore

import nada.layers.conv as conv
import nada.logging
from nada import hardware
from nada.jpype_utils import jpype_start
from nada.layer import Layer, LayerGenericsSerializer, layer_to_generics
from nada.serialize import DefaultSerializerConfig

# CONFIG_PATH = "/builds/esg/nada/misc/arria/model_params.json"
CONFIG_PATH = f"{Path(__file__).parent.parent}/misc/arria/model_params.json"

print("Current file path:", os.path.abspath(__file__))

spec = conv.ConvSpec()


def check_filters(layer: Layer, filters: dict) -> bool:

    for key, expected_value in filters.items():
        actual_value = None

        if key == "left_channel_par":
            actual_value = getattr(layer.configuration, "left_channel_par", None)
        elif key == "right_channel_par":
            actual_value = getattr(layer.configuration, "right_channel_par", None)
        elif key == "spatial_par":
            actual_value = getattr(layer.configuration, "spatial_par", None)
        elif key == "max_cpf":
            actual_cpf = getattr(layer, "cpf", float("inf"))
            if actual_cpf > expected_value:
                return False
            continue

        if actual_value != expected_value:
            return False

    return True


def check_dsp_constraint(layer: Layer, device, inf_only: bool) -> bool:
    left_par = getattr(layer.configuration, "left_channel_par", 1)
    right_par = getattr(layer.configuration, "right_channel_par", 1)
    spatial_par = getattr(layer.configuration, "spatial_par", 1)

    multiplier = 1 if inf_only else 3
    dsp_usage = left_par * right_par * spatial_par * multiplier

    return dsp_usage < device.dsps


def get_conv_config(
    model: dict, limit: int, filters: dict, find_min_cpf: bool = False
) -> Generator[Layer, None, None]:
    n = 0

    layer = Layer(
        "conv",
        spec,
        conv.ConvParameters(
            model["right_channels"],
            model["parameters"]["kernel_shape"],
            model["parameters"]["stride"],
            model["parameters"]["pre_pads"] + model["parameters"]["post_pads"],
        ),
        [model["shape"]],
    )
    spec.initialize(layer)
    # set flags
    inf_only = model["parameters"]["inference_only"]
    layer.flags["use_multipumping"] = model["parameters"]["use_multipumping"]
    layer.flags["inference_only"] = inf_only

    device = {
        "arria10gx1150": hardware.A10GX115,
        "agilex_intel_dev": hardware.AGILEX_INTEL_DEV,
        "agilex_ia_840f": hardware.AGILEX_IA_840F,
        "agilex_ia_860m": hardware.AGILEX_IA_860M,
    }[model["device"]]

    if find_min_cpf:
        min_cpf = None
        min_config = None

        for configuration in spec.all_configurations(layer, device):
            layer.configuration = configuration
            layer.cpf = spec.min_cpf(layer)

            if not check_dsp_constraint(layer, device, inf_only):
                continue

            if check_filters(layer, filters):
                if min_cpf is None or (layer.cpf is not None and layer.cpf < min_cpf):
                    min_cpf = layer.cpf
                    min_config = copy.deepcopy(layer)

        if min_config is not None:
            yield min_config
    else:
        for configuration in spec.all_configurations(layer, device):
            if n >= limit and limit != 0:
                break

            layer.configuration = configuration
            layer.cpf = spec.min_cpf(layer)

            if not check_dsp_constraint(layer, device, inf_only):
                continue

            if check_filters(layer, filters):
                yield copy.deepcopy(layer)
                n += 1


def main():
    jpype_start()
    nada.logging.setup(2, "nada-power-measurement-generate")

    parser = argparse.ArgumentParser()
    parser.add_argument(
        "-n",
        "--num",
        type=int,
        required=True,
        help="Number of configurations to generate",
    )
    parser.add_argument(
        "-l",
        "--list",
        action="store_true",
        help="List available models without generating vhdl",
    )
    parser.add_argument(
        "-m", "--min", action="store_true", help="Find layer with min cpf"
    )
    parser.add_argument(
        "-i", "--ignore", action="store_true", help="Ignore configurations except first"
    )
    args = parser.parse_args()

    with open(CONFIG_PATH, "r") as f:
        parsed = json.load(f)
        models = parsed["models"]
        start = time.time()
        filters = parsed["filters"]
        output_data = {}

        modelName = models[0]["name"]  # default assignment

        if args.ignore:
            models = [models[0]]
            print("\nIgnoring all but first model for generation")

        for model in models:
            print(f"\nModel: {model['name']}")

            modelName = model["name"] if not args.ignore else models[0]["name"]

            output_data[modelName] = {}

            configs = list(
                get_conv_config(model, args.num, filters, find_min_cpf=args.min)
            )

            if len(configs) == 0:
                print(f"No configurations found\n")
                raise ValueError("No valid configurations found")
            else:
                if args.min:
                    print(f"Found minimum CPF configuration: {configs[0].cpf}\n")
                else:
                    print(f"Found {len(configs)} configurations\n")

            for i, config in enumerate(configs):
                ser_cfg = DefaultSerializerConfig.add(LayerGenericsSerializer())
                serialized_data = ser_cfg.forward(config, Layer)
                output_data[modelName][f"config-{i}"] = serialized_data

                generics = layer_to_generics(config)
                print(f"{i}: {generics}")

                if not args.list:
                    JClass("nada.PowerMeasurement").generate(
                        generics,
                        model["time"],
                        f"rtl/{modelName}/config-{i}",
                        model["frequency"],
                        model["device"],
                    )

        if not args.list:
            os.makedirs("rtl", exist_ok=True)
            with open("rtl/generics_output.json", "w") as f:
                json.dump(output_data, f)

        print(f"\nGeneration took {time.time() - start:.2f} seconds.\n")


if __name__ == "__main__":
    main()
