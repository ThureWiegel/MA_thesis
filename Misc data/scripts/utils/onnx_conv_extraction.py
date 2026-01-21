import json
import os
import onnx

conv2d_dict = {}

# read filenames in onnx_exports
onnx_files = [f for f in os.listdir("./onnx_exports_combined") if f.endswith(".onnx")]


def get_attribute(node, attr_name, default=None):
    for attr in node.attribute:
        if attr.name == attr_name:
            # Handle different attribute types
            if attr.type == onnx.AttributeProto.INTS:
                return list(attr.ints)
            elif attr.type == onnx.AttributeProto.INT:
                return attr.i
            elif attr.type == onnx.AttributeProto.FLOATS:
                return list(attr.floats)
            elif attr.type == onnx.AttributeProto.FLOAT:
                return attr.f
            elif attr.type == onnx.AttributeProto.STRING:
                return attr.s.decode('utf-8')
    return default


for modelname in onnx_files:
    try:
        print(f"Processing {modelname.removesuffix('.onnx')}")
        model = onnx.load(f"./onnx_exports_combined/{modelname}")

        # Run shape inference to get tensor shapes
        try:
            model = onnx.shape_inference.infer_shapes(model)
        except Exception as e:
            print(f"  Warning: Shape inference failed: {e}")

        # Get the graph from the model
        graph = model.graph

        # Build a mapping of tensor names to their shapes
        tensor_shapes = {}
        for value_info in graph.value_info:
            shape = []
            for dim in value_info.type.tensor_type.shape.dim:
                if dim.dim_value:
                    shape.append(dim.dim_value)
                else:
                    shape.append(-1)  # Dynamic dimension
            tensor_shapes[value_info.name] = shape

        # Also add input shapes
        for input_info in graph.input:
            shape = []
            for dim in input_info.type.tensor_type.shape.dim:
                if dim.dim_value:
                    shape.append(dim.dim_value)
                else:
                    shape.append(-1)
            tensor_shapes[input_info.name] = shape

        # Also add output shapes
        for output_info in graph.output:
            shape = []
            for dim in output_info.type.tensor_type.shape.dim:
                if dim.dim_value:
                    shape.append(dim.dim_value)
                else:
                    shape.append(-1)
            tensor_shapes[output_info.name] = shape

        # Iterate through nodes and find Conv operations
        conv_count = 0
        for node in graph.node:
            if node.op_type == "Conv":
                conv_count += 1

                # Extract attributes
                kernel_shape = get_attribute(node, "kernel_shape", [])
                strides = get_attribute(node, "strides", [1, 1])
                pads = get_attribute(node, "pads", [0, 0, 0, 0])
                group = get_attribute(node, "group", 1)

                # Get input/output channel info from weights
                # Conv weight shape is typically [out_channels, in_channels/group, kernel_h, kernel_w]
                weight_name = node.input[1] if len(node.input) > 1 else None
                in_channels, out_channels = None, None

                if weight_name:
                    for initializer in graph.initializer:
                        if initializer.name == weight_name:
                            dims = list(initializer.dims)
                            if len(dims) == 4:
                                out_channels = dims[0]
                                in_channels = dims[1] * group  # Account for grouped convolutions
                            break

                # Check if bias exists
                has_bias = len(node.input) > 2

                # Handle padding format
                padding_list = pads if isinstance(pads, list) else [pads, pads]
                padding = [padding_list[0], padding_list[1]] if len(padding_list) >= 2 else padding_list

                # Get input and output spatial dimensions
                input_name = node.input[0]  # First input is the feature map
                output_name = node.output[0]  # First output

                in_h, in_w = None, None
                out_h, out_w = None, None

                if input_name in tensor_shapes:
                    input_shape = tensor_shapes[input_name]
                    # Shape is typically [batch, channels, height, width]
                    if len(input_shape) >= 4:
                        in_h = input_shape[2] if input_shape[2] > 0 else None
                        in_w = input_shape[3] if input_shape[3] > 0 else None

                if output_name in tensor_shapes:
                    output_shape = tensor_shapes[output_name]
                    if len(output_shape) >= 4:
                        out_h = output_shape[2] if output_shape[2] > 0 else None
                        out_w = output_shape[3] if output_shape[3] > 0 else None

                layer_info = {
                    "type": "Conv2d",
                    "in_channels": in_channels,
                    "out_channels": out_channels,
                    "kernel_size": kernel_shape if kernel_shape else None,
                    "stride": strides,
                    "padding": padding,
                    "group": group,
                    "bias": has_bias,
                    "in_h": in_h,
                    "in_w": in_w,
                    "out_h": out_h,
                    "out_w": out_w
                }

                conv2d_dict[f"{modelname.removesuffix('.onnx')}_{node.name}"] = layer_info

        print(f"  Found {conv_count} Conv layers")

    except Exception as e:
        print(f"Failed to process {modelname}: {e}")
        import traceback
        traceback.print_exc()
        continue

# Save the Conv2d layer information to a JSON file
with open("./dump/convs_onnx_combined.json", "w") as f:
    json.dump(conv2d_dict, f, indent=2)

print(f"\nTotal Conv layers extracted: {len(conv2d_dict)}")
