import importlib
from argparse import ArgumentParser
from math import prod

from build.build_command import model_names
from nada.layers import bias, conv, dense, depthwise, pointwise

parser = ArgumentParser("Print an estimate of the Flops per frame for a given model")
parser.add_argument(
    "model", choices=model_names(), help="Model defined in configs/models"
)
args = parser.parse_args()


print("Careful: This only considers a couple of layer types!")
print("")

model_module = importlib.import_module(f"configs.models.{args.model}")
model = model_module.model()

total_flops = 0
total_params = 0
total_convs = 0

for layer in model:
    if isinstance(layer.spec, pointwise.PointwiseSpec):
        total_flops += 3 * 2 * (prod(layer.right_shape) * layer.left_channels)
        total_params += layer.left_channels * layer.parameters.right_channels
        total_convs += 1
        print(layer.name)
    if isinstance(layer.spec, depthwise.DepthwiseSpec):
        total_flops += (
            3 * 2 * (prod(layer.right_shape) * prod(layer.parameters.kernel_shape))
        )
        total_params += layer.left_channels * prod(layer.parameters.kernel_shape)
        total_convs += 1
        print(layer.name)
    if isinstance(layer.spec, conv.ConvSpec):
        total_flops += (
            3
            * 2
            * (
                prod(layer.right_shape)
                * layer.left_channels
                * prod(layer.parameters.kernel_shape)
            )
        )
        total_params += (
            layer.left_channels
            * layer.parameters.right_channels
            * prod(layer.parameters.kernel_shape)
        )
        total_convs += 1
        print(layer.name)
    if isinstance(layer.spec, dense.DenseSpec):
        total_flops += 3 * 2 * (layer.left_channels * layer.parameters.right_channels)
        dense_params = layer.left_channels * layer.parameters.right_channels
        print(f"Dense layer has {dense_params} parameters")
        total_params += dense_params
    if isinstance(layer.spec, bias.BiasSpec):
        total_flops += 2 * (layer.channels)
        total_params += layer.channels

print(f"Model {model.name} requires a total of")
print(f"  ... {total_flops} flops")
print(f"  ... {total_params} parameters")
print(f"  ... {total_convs} convolution layers")
print(f"  ... {len(model)} layers")
