"""Minimal stub of ESG's internal ``epg`` package for the standalone evaluation.

``power_eval.py`` imports ``CIResources`` only for type hints and ``cast()``; the actual
cluster configuration is a plain ``dict`` loaded from the measurement JSON, so a dict
alias is sufficient to run the evaluation.
"""
from typing import Any, Dict

CIResources = Dict[str, Any]
