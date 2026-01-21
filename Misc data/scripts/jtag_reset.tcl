if { $::argc > 0 } {
  foreach hardware_name $::argv {
    puts "$hardware_name"
    set device_name [get_device_names -hardware_name $hardware_name]
    puts "$device_name"
    set info [get_insystem_source_probe_instance_info -device_name $device_name -hardware_name $hardware_name]
    if {[string first "NARE" $info] != -1} {
      puts "Found NARE nada reset. resetting..."
      start_insystem_source_probe -hardware_name $hardware_name -device_name $device_name
      write_source_data -instance_index 0 -value "1"
      write_source_data -instance_index 0 -value "0"
      end_insystem_source_probe
    } else {
      puts stderr "Did not find NARE nada reset"
      exit 2
    }
  }
} else {
  puts stderr "please pass fpga programmer name"
  exit 2
}