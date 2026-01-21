#!/usr/bin/env bash
set -e

BATCHSIZE=256
BATCHES_PER_EPOCH=
SAVE_EVERY=2000 #batches
EPOCHS=3
RECOVER_FROM_EPOCH=1
RECOVER_FROM_BATCH=0

FLAGS=(--save-every ${SAVE_EVERY} -e ${EPOCHS} --keep-all-snapsots --disable-validation)

if [[ -n "${BATCHES_PER_EPOCH}" ]]; then
  FRAMES_PER_EPOCH=$((BATCHES_PER_EPOCH * BATCHSIZE))
  FLAGS+=( -f "${FRAMES_PER_EPOCH}" )
  echo "Training ${EPOCHS} epochs with ${FRAMES_PER_EPOCH} frames each and recovering from epoch #${RECOVER_FROM_EPOCH}; batch #${RECOVER_FROM_BATCH}."
else
  echo "Training ${EPOCHS} epochs and recovering from epoch #${RECOVER_FROM_EPOCH}; batch #${RECOVER_FROM_BATCH}."
fi

# remove folders
rm -rf snapshots_tmp snapshots_tmp_cpy

uv run --locked nada train-setup-imagenet snapshots_tmp -b ${BATCHSIZE}

# # deactive OnlineNorm and Dropout
# python scripts/modify_snapshot.py snapshots_tmp/snapshot_0_0.pickle  --afwd 1 --abwd 1 --probability 0

uv run --locked nada train-fpga snapshots_tmp "${FLAGS[@]}"

cp -r snapshots_tmp snapshots_tmp_cpy
cd snapshots_tmp_cpy
ls | grep -xv "snapshot_${RECOVER_FROM_EPOCH}_${RECOVER_FROM_BATCH}.pickle" | xargs rm
cd ..

echo "Recovering from snapshot to compare with original."
uv run --locked nada train-fpga snapshots_tmp_cpy "${FLAGS[@]}"

echo "Comparing snapshot_${EPOCHS}_0.pickle"
python scripts/compare_snapshots.py snapshots_tmp/snapshot_${EPOCHS}_0.pickle snapshots_tmp_cpy/snapshot_${EPOCHS}_0.pickle #--layerwise-feedback

# # snapshot wise comparison
# for filename in $(ls -v snapshots_tmp_cpy/*.pickle); do
#   echo "Comparing $(basename ${filename})"
#   python scripts/compare_snapshots.py snapshots_tmp/$(basename ${filename}) snapshots_tmp_cpy/$(basename ${filename}) --layerwise-feedback
# done

# rm -r snapshots_tmp snapshots_tmp_cpy
