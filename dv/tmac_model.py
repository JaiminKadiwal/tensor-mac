"""Shared test helpers: parameters for this run and the width formulas from the spec.

PARAMS (env, e.g. "N=3,K=4") is set by the Makefile per run; dv/sim.py passes the same values to
the RTL, so the model and the DUT are always elaborated at the same size.
"""
import math
import os

DEFAULTS = {"N": 2, "DW": 8, "K": 8}


def params(**defaults):
    """Return this run's parameters: module defaults overridden by PARAMS."""
    p = dict(DEFAULTS, **defaults)
    for item in filter(None, os.environ.get("PARAMS", "").split(",")):
        name, value = item.split("=")
        p[name.strip()] = int(value)
    return p


def acc_w(dw, k):
    """Accumulator width: K worst-case products 2^(2DW-2) must fit signed. Matches tmac_pkg::acc_w."""
    return 2 * dw + (1 if k <= 1 else math.ceil(math.log2(k)))


def tile_latency(n, k):
    """First FEED cycle to settled result: wavefront fill/drain 2(N-1) plus accumulation depth K,
    plus one cycle for the MAC's product register."""
    return 2 * (n - 1) + k + 1


def operand(rng, dw):
    """Random signed DW-bit value; 10% of draws hit the extremes, where sign bugs live."""
    lo, hi = -(1 << (dw - 1)), (1 << (dw - 1)) - 1
    return rng.choice([lo, hi]) if rng.random() < 0.1 else rng.randint(lo, hi)


def pack(values, w):
    """Lane list -> packed bus int: values[0] in the lowest w bits (SV [N-1:0][w-1:0])."""
    mask = (1 << w) - 1
    return sum((v & mask) << (i * w) for i, v in enumerate(values))


def unpack(bus, count, w):
    """Packed bus (LogicArray or int) -> list of count signed w-bit values, lane 0 first."""
    raw = int(bus)
    out = []
    for i in range(count):
        v = (raw >> (i * w)) & ((1 << w) - 1)
        out.append(v - (1 << w) if v >> (w - 1) else v)
    return out
