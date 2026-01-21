nada_stream_proto = Proto("nada_stream", "NADA Stream")

message_counter = ProtoField.uint32("nada_stream.message_counter", "messageCounter", base.DEC)

source_layer = ProtoField.string("nada_stream.source_layer", "sourceLayer")
source_port = ProtoField.uint32("nada_stream.source_port", "sourcePort")
sink_layer = ProtoField.string("nada_stream.sink_layer", "sinkLayer")
sink_port = ProtoField.uint32("nada_stream.sink_port", "sinkPort")
direction = ProtoField.string("nada_stream.direction", "direction")
is_acknowledge = ProtoField.bool("nada_stream.is_acknowledge", "isAcknowledge")

nada_stream_proto.fields = { message_counter, source_layer, source_port, sink_layer, sink_port, direction, is_acknowledge }

-- Will be replaced by `nada make-dissector`
connections = {}

udp_dstport = Field.new("udp.dstport")
ip_dst = Field.new("ip.dst")

function nada_stream_proto.dissector(buffer, pinfo, tree)
   pinfo.cols.protocol = nada_stream_proto.name

   local subtree = tree:add(nada_stream_proto, buffer(), "NADA Stream Payload")
   subtree:add_le(message_counter, buffer(0, 4))
   if connections[tostring(ip_dst()())] ~= nil then
      local connection = connections[tostring(ip_dst()())][udp_dstport()()]
      if connection ~= nil then
         subtree:add(source_layer, connection["source_layer"])
         subtree:add(source_port, connection["source_port"])
         subtree:add(sink_layer, connection["sink_layer"])
         subtree:add(sink_port, connection["sink_port"])
         subtree:add(direction, connection["direction"])
         subtree:add(is_acknowledge, connection["is_acknowledge"])
      end
   end
   subtree:add(buffer(4), "Data:" .. buffer(4))
end

udp_table = DissectorTable.get("udp.port")
for port=0,100 do
   udp_table:add(port+1000, nada_stream_proto)
end
