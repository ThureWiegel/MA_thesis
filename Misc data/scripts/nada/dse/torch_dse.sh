#!/bin/bash
#
#SBATCH --mail-type=ALL
#SBATCH --mail-user=philipp.kreowsky@hhi.fraunhofer.de
#SBATCH --output=%j_%x.out
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --gpus=1
#SBATCH --mem=64G

#####################################################################################

# This included file contains the definition for $LOCAL_JOB_DIR to be used locally on the node.
source "/etc/slurm/local_job_dir.sh"

# The next line is optional and for job statistics only. You may omit it if you do not need statistics.
echo "$PWD/${SLURM_JOB_ID}_stats.out" > $LOCAL_JOB_DIR/stats_file_loc_cfg

# variables
LOCAL_RUN_DIR="${LOCAL_JOB_DIR}/job_results/__RUN_NAME__" # only used for logs
RUN_DIR=$DATA_CLUSTER/users/$USER/__NAME__/__RUN_NAME__ # snapshots
NADA_APPTAINER=/data/cluster/users/kreowsky/nada.sif


# Make a folder locally on the node for the job results.
# Only used for logs
mkdir -p $LOCAL_RUN_DIR/logs # for logs

echo "Extract ImageNet-complete.tar to ${LOCAL_JOB_DIR}/ImageNet-complete (~146 GB)"
time tar -C $LOCAL_JOB_DIR -xf $DATAPOOL1/datasets/ImageNet-complete.tar


echo "Run training"
apptainer run --nv --bind $LOCAL_JOB_DIR/ImageNet-complete:/opt/imagenet --bind $LOCAL_RUN_DIR/logs:/opt/nada/logs --bind $RUN_DIR:/opt/run $NADA_APPTAINER nada train-torch /opt/run --device cuda --use-cuda-on --workers=16 --save-every 100000 -e 150

# These commands copy all results generated in $LOCAL_JOB_DIR back to the submit folder regarding the job id.
cd "$LOCAL_JOB_DIR"
tar -cf zz_${SLURM_JOB_ID}.tar job_results
cp zz_${SLURM_JOB_ID}.tar $SLURM_SUBMIT_DIR
rm -rf ${LOCAL_JOB_DIR}/job_results
