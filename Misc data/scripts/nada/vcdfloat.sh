#!/bin/bash
Help()
{
   echo "Syntax: scriptTemplate [-h|k]"
   echo "h      Print this Help."
   echo "k      set to keep float exponent, mantissa and sign in place"
   echo "m      set monitor dir. default is ../_src/simWorkspace/ "
   echo
}
KEEP="NO"
SCRIPT_DIR=$(realpath "$(dirname "${BASH_SOURCE[0]}")")
MONITORDIR=$(realpath "${SCRIPT_DIR}/../simWorkspace/")
echo monitoring "$MONITORDIR"

while getopts "hkm:" option; do
   case $option in
    h) # display Help
        Help
        exit;;
    k) #
        KEEP="YES";;
    m)
        MONITORDIR=${OPTARG};;
    \?) # Invalid option
        echo "Error: Invalid option"
        exit;;
   esac
done

inotifywait -m -r -e close_write --format '%w%f' "${MONITORDIR}" | while read FILE
do
  if [[ ( $FILE == *.vcd ) && ( $FILE != *fixed.vcd ) ]]; then
    echo -n "fixing ${FILE#*../_src/}"
    start=`date +%s`
    python3 $SCRIPT_DIR"/vcdfloat.py" $FILE > ${FILE%.vcd}fixed.vcd
    if [[ "$KEEP" == "NO" ]]
    then
        sed -iE 's/\w*mantissa/zz_&/;s/\w*exponent/zz_&/;s/\w*sign/zz_&/' ${FILE%.vcd}fixed.vcd
    fi
    echo " ... done in $(($(date +%s) - $start )) seconds"
  fi
done
