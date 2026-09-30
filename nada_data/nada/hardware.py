"""Minimal shim of ``nada.hardware`` for the standalone evaluation.

The vendored ``power_eval.py`` only needs :func:`device_name_alternation` -- a regex
alternation of the device-family names that can appear in a build name (longest first),
used to parse the build name / device tag out of a measurement file stem.
"""
import re

# Device families that can appear in a build name (matches nada.hardware's
# available_device_descriptions names).
_DEVICE_NAMES = [
    "agilex_ia_840f",
    "agilex_ia_860m",
    "agilex_intel_dev",
    "arria10gx1150",
]


def device_name_alternation() -> str:
    names = sorted(set(_DEVICE_NAMES), key=len, reverse=True)
    return "|".join(re.escape(name) for name in names)
