# Run a dse for mobilenetv2_old

```bash
nada plan mobilenetv2_old agilex_all_in
python scripts/dse/torch_dse.py rtl/mobilenetv2_old/mobilenetv2_old.json scripts/dse/run0.py
scp -r scripts/dse/mobilenetv2_old/mobilenetv2_old_run0 vca-gpu-headnode.fe.hhi.de:/data/cluster/users/$USER
cd $DATA_CLUSTER/users/$USER/mobilenetv2_old_run0
for file in run_*.sh; do sbatch -p gpu4,gpu3  $file; done
```