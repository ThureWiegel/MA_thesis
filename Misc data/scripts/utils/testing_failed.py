import json
import pandas as pd

data = {}

with open('./results/rtl/generics_output.json', 'r') as file:
    data = json.load(file)


df = pd.read_csv('./results/csv/summary_power_results.csv')

# extract unique leftchannelpar, rightchannelpar, and spattial par values to list
leftchannelpar_values = df['leftChannelPar'].unique().tolist()
rightchannelpar_values = df['rightChannelPar'].unique().tolist()
spatialpar_values = df['spatialPar'].unique().tolist()

print("Unique valid leftchannelpar values:", leftchannelpar_values)
print("Unique valid rightchannelpar values:", rightchannelpar_values)
print("Unique valid spatialpar values:", spatialpar_values, "\n")
bad_configs = []

bad_lefpar = set()
bad_rightpar = set()
bad_spatpar = set()

for _, config in data['1-Arria'].items():
    if (config['leftChannelPar'] not in leftchannelpar_values):
        bad_lefpar.add(config['leftChannelPar'])
    elif (config['rightChannelPar'] not in rightchannelpar_values):
        bad_rightpar.add(config['rightChannelPar'])
    elif (config['spatialPar'] not in spatialpar_values):
        bad_spatpar.add(config['spatialPar'])

print("Unique bad leftchannelpar values:", bad_lefpar)
print("Unique bad rightchannelpar values:", bad_rightpar)
print("Unique bad spatialpar values:", bad_spatpar)

# for config in data['1-Arria']:
#     if config not in bad_configs:
#         print(f"Good: {config}")
